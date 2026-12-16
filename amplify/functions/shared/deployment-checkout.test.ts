import test from 'node:test';
import assert from 'node:assert/strict';
import {deploymentPublicWebBase, deploymentCheckoutHosts} from './public-web-base';
test('checkout links and payment redirects stay on their own environment by default',()=>{
  assert.equal(deploymentPublicWebBase({AWS_BRANCH:'testing',AMPLIFY_DATA_BUSINESS_ENV:'prod'}),'https://testing.cleerpayments.com');
  assert.equal(deploymentCheckoutHosts({AWS_BRANCH:'testing'}),'testing.cleerpayments.com');
  assert.equal(deploymentCheckoutHosts({AWS_BRANCH:'main'}),'app.cleerpayments.com,cleerpayments.com');
  assert.equal(deploymentPublicWebBase({}),'https://staging.cleerpayments.com');
  assert.equal(deploymentCheckoutHosts({PUBLIC_WEB_BASE:'https://custom.example'}),'custom.example');
  assert.throws(()=>deploymentPublicWebBase({PUBLIC_WEB_BASE:'http://example.com'}));
});
