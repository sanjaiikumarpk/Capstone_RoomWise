'use strict';
const R=window.RoomWise, $=id=>document.getElementById(id), key='roomwise-reservations-v1';
let records=[];
const message=(text,error=false)=>{$('message').textContent=text;$('message').classList.toggle('error',error);};
try{const saved=JSON.parse(localStorage.getItem(key)||'[]');if(Array.isArray(saved))records=saved;else throw Error('Invalid storage');}catch{message('Saved reservations could not be loaded.',true);}
function save(next){try{localStorage.setItem(key,JSON.stringify(next));records=next;return true;}catch{message('Unable to save to this browser. Check storage settings.',true);return false;}}
function option(select,value,label){const o=document.createElement('option');o.value=value;o.textContent=label;select.append(o);}
R.rooms.forEach(r=>option($('room'),r.id,r.name+' (capacity '+r.capacity+')'));
R.slots.forEach(s=>option($('slot'),s,s));
$('date').min=R.today();$('date').value=R.today();
function updateAttendeeLimit(){
  const room=R.rooms.find(r=>r.id===$('room').value);
  const attendee=$('attendeeCount');
  if(room){attendee.max=String(room.capacity);attendee.disabled=false;}
  else{attendee.max='';attendee.disabled=true;}
  if(room&&attendee.value){
    try{R.validateAttendeeCount(room.id,attendee.value);message(`Capacity for ${room.name}: ${room.capacity} attendees.`);}
    catch(err){message(err.message,true);}
  }
}
updateAttendeeLimit();
$('room').addEventListener('change',updateAttendeeLimit);
function cell(row,primary,secondary){const td=document.createElement('td');td.textContent=primary;if(secondary){const small=document.createElement('small');small.textContent=secondary;td.append(small);}row.append(td);return td;}
function render(){
  const t=R.totals(records);Object.keys(t).forEach(k=>$(k).textContent=t[k]);
  const filter=$('filter').value;
  const visible=records.filter(r=>filter==='all'||r.status===filter).slice().reverse();
  $('records').replaceChildren();$('empty').hidden=visible.length!==0;
  for(const r of visible){
    const row=document.createElement('tr');cell(row,r.purpose,R.rooms.find(x=>x.id===r.room)?.name||r.room);
    cell(row,r.date,r.slot);
    cell(row,R.attendeeLabel(r));
    const td=cell(row,'');const tag=document.createElement('span');tag.className='status '+r.status;tag.textContent=r.status==='active'?'Active':'Cancelled';td.append(tag);
    const act=cell(row,'');
    if(r.status==='active'){const b=document.createElement('button');b.type='button';b.className='cancel';b.textContent='Cancel';b.setAttribute('aria-label','Cancel '+r.purpose);b.addEventListener('click',()=>{try{if(save(R.cancel(records,r.id))){message('Reservation cancelled.');render();}}catch(e){message(e.message,true);}});act.append(b);}else act.textContent='—';
    $('records').append(row);
  }
}
function uniqueId(){return globalThis.crypto?.randomUUID?.()||Date.now().toString(36)+'-'+Math.random().toString(36).slice(2);}
$('booking-form').addEventListener('submit',e=>{
 e.preventDefault();
 try{const next=R.reserve(records,{purpose:$('purpose').value,room:$('room').value,attendeeCount:$('attendeeCount').value,date:$('date').value,slot:$('slot').value},uniqueId());if(save(next)){$('purpose').value='';$('attendeeCount').value='';message('Reservation created.');render();}}
 catch(err){message(err.message,true);}
});
$('filter').addEventListener('change',render);
fetch('version.json',{cache:'no-store'}).then(r=>{if(!r.ok)throw Error('Version unavailable');return r.json();}).then(v=>{$('version').textContent=v.version+' / '+v.commit.slice(0,12);}).catch(()=>{$('version').textContent='Version unavailable';});
render();
