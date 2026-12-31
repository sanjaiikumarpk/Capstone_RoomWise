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
  function validateAttendeeCount(roomId,attendeeCount){
    const room=rooms.find(r=>r.id===roomId);
    if(!room) throw new Error('Choose an available meeting room.');
    if(attendeeCount===undefined||attendeeCount===null||typeof attendeeCount==='string'&&attendeeCount.trim()==='')
      throw new Error('Enter the number of attendees.');
    if(typeof attendeeCount==='number'&&(!Number.isFinite(attendeeCount)||!Number.isInteger(attendeeCount)))
      throw new Error('Attendee count must be a positive whole number.');
    if(typeof attendeeCount==='string'&&!/^\d+$/.test(attendeeCount.trim()))
      throw new Error('Attendee count must be a positive whole number.');
    if(typeof attendeeCount!=='number'&&typeof attendeeCount!=='string')
      throw new Error('Attendee count must be a positive whole number.');
    const count=Number(attendeeCount);
    if(!Number.isSafeInteger(count)||count<1)
      throw new Error('Attendee count must be at least 1.');
    if(count>room.capacity)
      throw new Error(`${room.name} capacity is ${room.capacity} attendees.`);
    return count;
  }
  function attendeeLabel(record){
    if(!record||record.attendeeCount===undefined||record.attendeeCount===null||record.attendeeCount==='')
      return 'Not recorded';
    return String(record.attendeeCount);
  }
  function reserve(records,input,id,minDate=today()){
    const purpose=typeof input.purpose==='string'?input.purpose.trim():'';
    if(!purpose||purpose.length>60) throw new Error('Enter a meeting purpose (1–60 characters).');
    const room=rooms.find(r=>r.id===input.room);
    if(!room) throw new Error('Choose an available meeting room.');
    if(!validDate(input.date)||input.date<minDate) throw new Error('Choose today or a future date.');
    if(!slots.includes(input.slot)) throw new Error('Choose a valid time slot.');
    let attendeeCount;
    if(Object.prototype.hasOwnProperty.call(input,'attendeeCount'))
      attendeeCount=validateAttendeeCount(room.id,input.attendeeCount);
    if(records.some(r=>r.status==='active'&&r.room===input.room&&r.date===input.date&&r.slot===input.slot))
      throw new Error('This room is already reserved for that time.');
    if(records.some(r=>r.id===id)) throw new Error('Duplicate reservation ID.');
    const booking={id,purpose,room:input.room,date:input.date,slot:input.slot,status:'active'};
    if(attendeeCount!==undefined) booking.attendeeCount=attendeeCount;
    return [...records,booking];
  }
  function cancel(records,id){
    if(!records.some(r=>r.id===id&&r.status==='active')) throw new Error('Active reservation not found.');
    return records.map(r=>r.id===id?{...r,status:'cancelled'}:r);
  }
  function totals(records){return {total:records.length,active:records.filter(r=>r.status==='active').length,cancelled:records.filter(r=>r.status==='cancelled').length};}
  return {rooms,slots,today,validateAttendeeCount,attendeeLabel,reserve,cancel,totals};
});
