import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildSync } from 'esbuild';
import { Stack, Token } from 'aws-cdk-lib';
import { CfnDataSource, CfnFunctionConfiguration, CfnResolver } from 'aws-cdk-lib/aws-appsync';
import { PolicyStatement, Role, ServicePrincipal } from 'aws-cdk-lib/aws-iam';
import type { ITable } from 'aws-cdk-lib/aws-dynamodb';

const here = dirname(fileURLToPath(import.meta.url));

function bundle(file: string): string {
    const { outputFiles } = buildSync({
        entryPoints: [join(here, file)],
        bundle: true,
        write: false,
        format: 'esm',
        target: 'esnext',
        external: ['@aws-appsync/*'],
    });
    return outputFiles[0].text;
}

// Set once installed apps have updated to clientWrite: the app can no longer write these records directly.
const LOCKABLE_FIELDS = ['Mutation.updateAgreement', 'Mutation.updateMilestone', 'Mutation.createMilestone', 'Mutation.createTransaction', 'Mutation.updateTransaction'];
const clientWritesLocked = process.env.LOCK_CLIENT_ACCESS === 'true';

const STATIC_FIELDS = [
    'Mutation.createAgreement', 'Mutation.deleteAgreement',
    'Mutation.createMilestone', 'Mutation.deleteMilestone',
    'Mutation.createPayout', 'Mutation.updatePayout', 'Mutation.deletePayout',
    'Mutation.createRefund', 'Mutation.updateRefund', 'Mutation.deleteRefund',
    'Mutation.updateDispute', 'Mutation.deleteDispute',
    'Query.listPayoutDestinations',
    'Mutation.createUser', 'Mutation.deleteUser', 'Mutation.createStatusHistory', 'Mutation.createDispute', 'Mutation.createRating',
    'Mutation.createAgreementMessage', 'Mutation.createPayoutDestination',
];

interface Resources {
    apiId: string;
    resolvers: Record<string, CfnResolver>;
    tables: Record<string, ITable>;
}

/** Puts a guard in front of the generated resolvers. Every resolver it can't find fails the build. */
export function installWriteGuard({ apiId, resolvers, tables }: Resources) {
    const find = (field: string) => {
        const [type, name] = field.split('.');
        const match = Object.entries(resolvers).find(([, r]) => r.typeName === type && r.fieldName === name);
        if (!match) throw new Error(`Write guard: resolver not found for ${field}`);
        return match[1];
    };

    const makeFunction = (resolver: CfnResolver, id: string, file: string, dataSourceName: string) =>
        new CfnFunctionConfiguration(Stack.of(resolver), id, {
            apiId,
            name: id,
            dataSourceName,
            runtime: { name: 'APPSYNC_JS', runtimeVersion: '1.0.0' },
            code: bundle(file),
        });

    const noneSource = (resolver: CfnResolver, id: string) =>
        new CfnDataSource(Stack.of(resolver), id, { apiId, name: id, type: 'NONE' });

    const tableSource = (resolver: CfnResolver, id: string, table: ITable) => {
        const scope = Stack.of(resolver);
        const role = new Role(scope, `${id}Role`, { assumedBy: new ServicePrincipal('appsync.amazonaws.com') });
        role.addToPolicy(new PolicyStatement({ actions: ['dynamodb:GetItem'], resources: [table.tableArn] }));
        return new CfnDataSource(scope, id, {
            apiId,
            name: id,
            type: 'AMAZON_DYNAMODB',
            serviceRoleArn: role.roleArn,
            dynamoDbConfig: { tableName: table.tableName, awsRegion: Stack.of(table).region },
        });
    };

    const prepend = (resolver: CfnResolver, functions: CfnFunctionConfiguration[]) => {
        const pipeline = resolver.pipelineConfig as CfnResolver.PipelineConfigProperty | undefined;
        if (!pipeline || Token.isUnresolved(pipeline) || !pipeline.functions) {
            throw new Error(`Write guard: ${resolver.typeName}.${resolver.fieldName} is not an editable pipeline`);
        }
        resolver.pipelineConfig = {
            functions: [...functions.map(f => f.attrFunctionId), ...pipeline.functions],
        };
    };

    if (clientWritesLocked) {
        for (const field of LOCKABLE_FIELDS) {
            const resolver = find(field);
            const id = `WriteGuardLocked${field.replace('.', '')}`;
            const source = noneSource(resolver, `${id}None`);
            const fn = makeFunction(resolver, id, 'locked.ts', source.name);
            fn.addDependency(source);
            prepend(resolver, [fn]);
        }
    }

    for (const field of STATIC_FIELDS.filter((f) => !(clientWritesLocked && LOCKABLE_FIELDS.includes(f)))) {
        const resolver = find(field);
        const id = `WriteGuard${field.replace('.', '')}`;
        const source = noneSource(resolver, `${id}None`);
        const fn = makeFunction(resolver, id, 'static.ts', source.name);
        fn.addDependency(source);
        prepend(resolver, [fn]);
    }

    const updateAgreement = find('Mutation.updateAgreement');
    const agreementSource = tableSource(updateAgreement, 'WriteGuardAgreementSource', tables['Agreement']);
    const agreementGuard = makeFunction(updateAgreement, 'WriteGuardUpdateAgreement', 'agreement.ts', agreementSource.name);
    agreementGuard.addDependency(agreementSource);
    prepend(updateAgreement, [agreementGuard]);

    const updateMilestone = find('Mutation.updateMilestone');
    const milestoneSource = tableSource(updateMilestone, 'WriteGuardMilestoneSource', tables['Milestone']);
    const parentSource = tableSource(updateMilestone, 'WriteGuardMilestoneParentSource', tables['Agreement']);
    const milestoneLoad = makeFunction(updateMilestone, 'WriteGuardMilestoneLoad', 'milestone-load.ts', milestoneSource.name);
    const milestoneCheck = makeFunction(updateMilestone, 'WriteGuardMilestoneCheck', 'milestone-check.ts', parentSource.name);
    milestoneLoad.addDependency(milestoneSource);
    milestoneCheck.addDependency(parentSource);
    prepend(updateMilestone, [milestoneLoad, milestoneCheck]);

    const chat = find('Mutation.createAgreementMessage');
    const chatSource = tableSource(chat, 'WriteGuardChatAgreementSource', tables['Agreement']);
    const chatGuard = makeFunction(chat, 'WriteGuardChatAcceptance', 'chat.ts', chatSource.name);
    chatGuard.addDependency(chatSource);
    prepend(chat, [chatGuard]);

    const updateUser = find('Mutation.updateUser');
    const userSource = tableSource(updateUser, 'WriteGuardUserSource', tables['User']);
    const userGuard = makeFunction(updateUser, 'WriteGuardUpdateUser', 'user.ts', userSource.name);
    userGuard.addDependency(userSource);
    prepend(updateUser, [userGuard]);
}
