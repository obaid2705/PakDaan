// Builds the SQL that copies the question bank from index.html into private.questions,
// so the question report list (private.question_flags) can show each question's words.
// Run: node tools/question-bank-sql.js index.html > bank.sql, then run bank.sql in Supabase's SQL editor.
// It adds new questions and updates changed ones. Add a number to split it into that many parts.
const fs=require('fs');const src=fs.readFileSync(process.argv[2],'utf8').split('\n');const parts=+process.argv[3]||1;
const a=src.findIndex(l=>l.startsWith('const CATS='));const b=src.findIndex(l=>l.startsWith('const QS=[]'));
const m={exports:{}};new Function('module',src.slice(a,b+1).join('\n')+'\nmodule.exports={QS,CATS,CORDER};')(m);const {QS,CATS,CORDER}=m.exports;
const topic=`case regexp_replace(x->>0, '[0-9]+$', '') ${CORDER.map(c=>`when '${c}' then '${CATS[c].n.replace(/'/g,"''")}'`).join(' ')} else '' end`;
const size=Math.ceil(QS.length/parts);
for(let i=0;i<QS.length;i+=size){const j=JSON.stringify(QS.slice(i,i+size).map(q=>[q.id,q.d,q.q,q.a,...q.w]));
 if(j.includes('$j$'))throw new Error('text holds $j$');
 process.stdout.write(`insert into private.questions (id, topic, stars, question, answer, wrong, explanation)
select x->>0, ${topic}, (x->>1)::smallint, x->>2, x->>3, array[x->>4, x->>5, x->>6], ''
from json_array_elements($j$${j}$j$::json) x
on conflict (id) do update set topic = excluded.topic, stars = excluded.stars, question = excluded.question,
  answer = excluded.answer, wrong = excluded.wrong;
`)}
