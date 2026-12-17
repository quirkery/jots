const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const html = fs.readFileSync(path.join(__dirname, '../Resources/editor.html'), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];
let clock=0, serial=0;
const timers=new Map(), messages=[], elements={}, listeners={};
function element(){return {hidden:true,value:'',text:'',innerHTML:'',dataset:{},style:{setProperty(){}},setAttribute(){},addEventListener(){}};}
const context={console,dispatchComposition:(type,target)=>listeners[type]({target}),document:{getElementById(id){return elements[id]??=element();},addEventListener(type,listener){listeners[type]=listener;},documentElement:{style:{setProperty(){}}}},webkit:{messageHandlers:{app:{postMessage(m){messages.push(m);}}}},addEventListener(){},requestAnimationFrame(){return 0;},cancelAnimationFrame(){},setTimeout(fn,delay){const id=++serial;timers.set(id,{fn,at:clock+delay});return id;},clearTimeout(id){timers.delete(id);},getSelection(){return {isCollapsed:true};}};
context.window=context;
vm.createContext(context);
vm.runInContext(fs.readFileSync(path.join(__dirname,'../Resources/gfm.js'),'utf8'),context);
vm.runInContext(script,context);
function run(code){return vm.runInContext(code,context);}
function tick(ms){const end=clock+ms;for(;;){const next=[...timers].sort((a,b)=>a[1].at-b[1].at).find(x=>x[1].at<=end);if(!next)break;clock=next[1].at;timers.delete(next[0]);next[1].fn();}clock=end;}
run(`var renders=[];editor={text:'',innerHTML:'',dataset:{savedHTML:''}};active=0;blocks=[''];document.activeElement=editor;sourceOf=node=>node.text;markedSource=()=>editor.text+CARET;liveRender=source=>renders.push(source);bindTextInput(editor);`);
function input(text,props={}){context.textForTest=text;context.eventForTest=props;run('editor.text=textForTest;editor.innerHTML=textForTest;editor.oninput(eventForTest);');}
run('dispatchComposition("compositionstart",editor);');
for(const text of ['d','do','dou','dou y','dou yin'])input(text,{isComposing:true,inputType:'insertCompositionText'});
tick(1000);assert.equal(run('renders.length'),0);assert.equal(messages.filter(m=>m.type==='save').length,0);
run('dispatchComposition("compositionend",editor);');assert.equal(run('renders.length'),0);
input('抖音',{isComposing:false,inputType:'insertFromComposition'});tick(0);
assert.equal(messages.at(-1).value,'抖音');assert.equal(run('renders.at(-1)'),'抖音');
tick(100);run('dispatchComposition("compositionstart",editor);');input('抖音kai dian',{isComposing:true,inputType:'insertCompositionText'});tick(1000);
assert.equal(run('renders.length'),1);assert.equal(messages.at(-1).value,'抖音');
run('dispatchComposition("compositionend",editor);');input('抖音开店',{isComposing:false,inputType:'insertFromComposition'});tick(0);
assert.equal(messages.at(-1).value,'抖音开店');assert.equal(run('renders.length'),2);tick(600);assert.equal(run('renders.length'),2);
// Another WebKit ordering: input still marked as composing after compositionend.
run('dispatchComposition("compositionstart",editor);dispatchComposition("compositionend",editor);');input('抖音开店中文',{isComposing:true,inputType:'insertCompositionText'});tick(0);
assert.equal(messages.at(-1).value,'抖音开店中文');assert.equal(run('renders.length'),3);
// Idle periods do not trigger an additional render.
input('抖音开店中文a',{inputType:'insertText'});tick(100);input('抖音开店中文ab',{inputType:'insertText'});tick(600);assert.equal(run('renders.length'),5);
input('和',{inputType:'insertText'});tick(10000);
input('和H',{inputType:'insertText'});tick(10000);
input('和HR',{inputType:'insertText'});tick(10000);
assert.equal(run('renders.length'),8);
run('dispatchComposition("compositionstart",editor);');
for(const text of ['和HRg','和HRgou','和HRgou tong'])input(text,{isComposing:true,inputType:'insertCompositionText'});
tick(10000);assert.equal(messages.at(-1).value,'和HR');
run('dispatchComposition("compositionend",editor);');input('和HR沟通',{isComposing:false,inputType:'insertFromComposition'});tick(10000);
assert.equal(messages.at(-1).value,'和HR沟通');assert.equal(run('renders.at(-1)'),'和HR沟通');
input('和HR沟通，11月',{inputType:'insertText'});tick(10000);
run('dispatchComposition("compositionstart",editor);');input('和HR沟通，11月kai hui',{isComposing:true,inputType:'insertCompositionText'});tick(10000);
assert.equal(messages.at(-1).value,'和HR沟通，11月');
run('dispatchComposition("compositionend",editor);');input('和HR沟通，11月开会',{isComposing:false,inputType:'insertFromComposition'});tick(10000);
assert.equal(messages.at(-1).value,'和HR沟通，11月开会');assert.equal(run('renders.at(-1)'),'和HR沟通，11月开会');
// Raw Markdown composition uses the same guards and never renders.
run("sourceMode=true;dispatchComposition('compositionstart',$('sourceEditor'));$('sourceEditor').value='pin yin';$('sourceEditor').oninput({isComposing:true});");
const count=messages.length;tick(1000);assert.equal(messages.length,count);
run("dispatchComposition('compositionend',$('sourceEditor'));$('sourceEditor').value='**抖音开店**';$('sourceEditor').oninput({inputType:'insertFromComposition',isComposing:false});");tick(1000);
assert.equal(messages.at(-1).value,'**抖音开店**');assert.equal(run('renders.at(-1)'),'和HR沟通，11月开会');
console.log('PASS: IME event order, committed input only, consecutive Chinese phrases, mixed-language input, pauses, and raw Markdown input');
