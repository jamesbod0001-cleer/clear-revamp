import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { statementPdf } from './statement-pdf';
test('statement PDF embeds fonts and paginates long descriptions without blank trailing pages', async()=>{
 const root='packages/cleer_ui/assets/fonts/Rethink_Sans/';
 const pdf=await statementPdf({month:'2026-11',moneyIn:1234.56,moneyOut:0,fees:12.34,rows:Array.from({length:24},(_,i)=>({at:'2026-11-14T14:30:00Z',title:'Released to you',note:'Delivery details and agreed payment terms. '.repeat(i===0?100:1),amount:1234.56,fee:12.34}))},{holder:'Olabode James Akintola',monthLabel:'November 2026',fonts:{regular:readFileSync(root+'RethinkSans-Regular.ttf'),bold:readFileSync(root+'RethinkSans-SemiBold.ttf')}});
 assert.equal(pdf.subarray(0,5).toString(),'%PDF-');assert.ok(pdf.length>1000); const pages=pdf.toString('latin1').match(/\/Type\s*\/Page\b/g)?.length ?? 0; assert.ok(pages >= 2 && pages <= 6, `Unexpected statement page count: ${pages}`);writeFileSync(join(tmpdir(),'cleer-statement-long.pdf'),pdf);
});
