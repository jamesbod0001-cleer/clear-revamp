/** Manual testing-only validation. No inference or provider message is sent. */
import assert from 'node:assert/strict';
import { meteredInference, chooseAiModel } from '../amplify/functions/shared/ai-cost-controls';
async function main(){
 if(!process.env.AI_BUDGET_TABLE?.includes('testing-branch-'))throw new Error('Testing allowance table required');
 let called=0;
 await meteredInference({model:chooseAiModel('SUPPORT','hello'),max_tokens:1,messages:[{role:'user',content:'Local delivery stub; no model call'}]},async()=>{called++;return{usage:{input_tokens:0,output_tokens:0}};},'DIAGNOSTIC_NO_INFERENCE');
 assert.equal(called,1);console.info('Live DynamoDB allowance reservation and zero-usage settlement passed; no inference sent.');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
