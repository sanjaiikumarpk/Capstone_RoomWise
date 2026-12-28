(function(root,factory){
  const api=factory();
  if(typeof module==='object' && module.exports) module.exports=api;
  else root.RoomWise=api;
})(typeof globalThis!=='undefined'?globalThis:this,function(){
  'use strict';
  const rooms=[{id:'cedar',name:'Cedar',capacity:6},{id:'maple',name:'Maple',capacity:12},{id:'oak',name:'Oak',capacity:20}];
  const slots=['09:00–10:00','10:00–11:00','11:00–12:00','14:00–15:00','15:00–16:00','16:00–17:00'];
  const validDate=v=>{
    if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)) return false;
    const d=new Date(v+'T00:00:00Z');
    return !Number.isNaN(d.getTime()) && d.toISOString().slice(0,10)===v;
  };
  const today=()=>{
    const d=new Date();
    return [d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-');
  };
  function reserve(records,input,id,minDate=today()){
    const purpose=typeof input.purpose==='string'?input.purpose.trim():'';
    if(!purpose||purpose.length>60) throw new Error('Enter a meeting purpose (1–60 characters).');
    if(!rooms.some(r=>r.id===input.room)) throw new Error('Choose an available meeting room.');
    if(!validDate(input.date)||input.date<minDate) throw new Error('Choose today or a future date.');
    if(!slots.includes(input.slot)) throw new Error('Choose a valid time slot.');
    if(records.some(r=>r.status==='active'&&r.room===input.room&&r.date===input.date&&r.slot===input.slot))
      throw new Error('This room is already reserved for that time.');
    if(records.some(r=>r.id===id)) throw new Error('Duplicate reservation ID.');
    return [...records,{id,purpose,room:input.room,date:input.date,slot:input.slot,status:'active'}];
  }
  function cancel(records,id){
    if(!records.some(r=>r.id===id&&r.status==='active')) throw new Error('Active reservation not found.');
    return records.map(r=>r.id===id?{...r,status:'cancelled'}:r);
  }
  function totals(records){return {total:records.length,active:records.filter(r=>r.status==='active').length,cancelled:records.filter(r=>r.status==='cancelled').length};}
  return {rooms,slots,today,reserve,cancel,totals};
});
