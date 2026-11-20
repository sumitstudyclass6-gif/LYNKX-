const fs=require('fs');
let s=fs.readFileSync('index.html','utf8');

const helpers=`let REAL_PROFILES=[],REAL_BUSY=false,REAL_ERROR='',REAL_REQ=new Set(),REAL_SEQ=0;
function realRows(){
 if(!S.q.trim())return '<p class="m" style="text-align:center;padding:25px">Search username to find real users.</p>';
 if(REAL_BUSY)return '<p class="m" style="text-align:center;padding:25px">🔎 Searching online…</p>';
 if(REAL_ERROR)return '<p class="m" style="text-align:center;padding:25px">⚠️ '+esc(REAL_ERROR)+'</p>';
 if(!REAL_PROFILES.length)return '<p class="m" style="text-align:center;padding:25px">No users found.</p>';
 return REAL_PROFILES.map(u=>'<div class="g row"><span>👤</span><div class="fx"><b>'+esc(u.display_name||u.username||'User')+'</b><br><small>@'+esc(u.username||'')+'</small></div>'+(REAL_REQ.has(u.id)?'<button class="bt gh" disabled>Requested ✓</button>':'<button class="bt" data-a="rfr" data-v="'+esc(u.id)+'">＋ Add</button>')+'</div>').join('');
}
async function realSearch(q){
 q=String(q||'').trim().replace(/^@/,'').toLowerCase();const seq=++REAL_SEQ;
 REAL_PROFILES=[];REAL_ERROR='';
 if(q.length<2){REAL_BUSY=false;fill();return}
 REAL_BUSY=true;fill();
 try{
  const {data:{user}}=await supabaseClient.auth.getUser();
  if(!user)throw Error('Please login first');
  const {data,error}=await supabaseClient.from('profiles').select('id,username,display_name,bio').ilike('username',q+'%').neq('id',user.id).limit(20);
  if(seq!==REAL_SEQ)return;if(error)throw error;REAL_PROFILES=data||[];
 }catch(e){if(seq===REAL_SEQ)REAL_ERROR=e.message||'Search failed'}
 if(seq===REAL_SEQ){REAL_BUSY=false;fill()}
}
async function realSend(id){
 try{
  const {data:{user},error:ue}=await supabaseClient.auth.getUser();
  if(ue||!user){toast('Please login first');return}
  const {error}=await supabaseClient.from('friend_requests').insert({sender_id:user.id,receiver_id:id,status:'pending'});
  if(error){toast(error.message||'Request failed');return}
  REAL_REQ.add(id);toast('Friend request sent ✓');fill();
 }catch(e){toast(e.message||'Request failed')}
}
`;

const target="function fill(){const e=$('#lst');if(e)e.innerHTML=lst()}";
if(!s.includes(target)||!s.includes("if(i=='q'){S.q=e.target.value;fill()}")||!s.includes("fr(v){const u=U[v];")){
 console.error('❌ Match not found; restored source untouched');process.exit(1);
}
s=s.replace(target,helpers+"function fill(){const e=$('#lst');if(e)e.innerHTML=S.q.trim()?realRows():lst()}",);
s=s.replace("if(i=='q'){S.q=e.target.value;fill()}","if(i=='q'){S.q=e.target.value;REAL_PROFILES=[];fill();realSearch(S.q)}");
s=s.replace("fr(v){const u=U[v];","rfr(v){realSend(v)},fr(v){const u=U[v];");

if(!s.includes('function realRows()')||!s.includes('rfr(v){realSend(v)')){console.error('❌ Verification failed');process.exit(1)}
fs.writeFileSync('index.html',s);
console.log('✅ Safe patch applied');
