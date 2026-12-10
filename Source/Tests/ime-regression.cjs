const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const html = fs.readFileSync(path.join(__dirname, '../Resources/editor.html'), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];
let clock=0, serial=0;
const timers=new Map(), messages=[], elements={};
function element(){return {hidden:true,value:'',text:'',innerHTML:'',dataset:{},style:{setProperty(){}},setAttribute(){},addEventListener(){}};}
const context={console,document:{getElementById(id){return elements[id]??=element();},addEventListener(){},documentElement:{style:{setProperty(){}}}},webkit:{messageHandlers:{app:{postMessage(m){messages.push(m);}}}},addEventListener(){},requestAnimationFrame(){return 0;},cancelAnimationFrame(){},setTimeout(fn,delay){const id=++serial;timers.set(id,{fn,at:clock+delay});return id;},clearTimeout(id){timers.delete(id);},getSelection(){return {isCollapsed:true};}};
context.window=context;
vm.createContext(context);
vm.runInContext(fs.readFileSync(path.join(__dirname,'../Resources/gfm.js'),'utf8'),context);
vm.runInContext(script,context);
function run(code){return vm.runInContext(code,context);}
function tick(ms){const end=clock+ms;for(;;){const next=[...timers].sort((a,b)=>a[1].at-b[1].at).find(x=>x[1].at<=end);if(!next)break;clock=next[1].at;timers.delete(next[0]);next[1].fn();}clock=end;}
run(`var rewrites=0;editor={text:'',innerHTML:'',dataset:{savedHTML:''}};active=0;blocks=[''];document.activeElement=editor;sourceOf=node=>node.text;markedSource=()=>editor.text+CARET;restore=()=>{rewrites++;};bindTextInput(editor);`);
function input(text,props={}){context.textForTest=text;context.eventForTest=props;run('editor.text=textForTest;editor.innerHTML=textForTest;editor.oninput(eventForTest);');}
run('editor.oncompositionstart();');
for(const text of ['d','do','dou','dou y','dou yin'])input(text,{isComposing:true,inputType:'insertCompositionText'});
tick(1000);assert.equal(run('rewrites'),0);assert.equal(messages.filter(m=>m.type==='save').length,0);
run('editor.oncompositionend();');assert.equal(run('rewrites'),0);
input('抖音',{isComposing:false,inputType:'insertFromComposition'});tick(0);
assert.equal(messages.at(-1).value,'抖音');assert.equal(run('rewrites'),0);
tick(100);run('editor.oncompositionstart();');input('抖音kai dian',{isComposing:true,inputType:'insertCompositionText'});tick(1000);
assert.equal(run('rewrites'),0);assert.equal(messages.at(-1).value,'抖音');
run('editor.oncompositionend();');input('抖音开店',{isComposing:false,inputType:'insertFromComposition'});tick(0);
assert.equal(messages.at(-1).value,'抖音开店');assert.equal(run('rewrites'),0);tick(600);assert.equal(run('rewrites'),0);
// Another WebKit ordering: input still marked as composing after compositionend.
run('editor.oncompositionstart();editor.oncompositionend();');input('抖音开店中文',{isComposing:true,inputType:'insertCompositionText'});tick(0);
assert.equal(messages.at(-1).value,'抖音开店中文');assert.equal(run('rewrites'),0);
// Ordinary keystrokes and idle periods never replace the editable DOM.
input('抖音开店中文a',{inputType:'insertText'});tick(100);input('抖音开店中文ab',{inputType:'insertText'});tick(599);assert.equal(run('rewrites'),0);tick(1);assert.equal(run('rewrites'),0);
// Pending renders cannot mutate another editor or a selection range.
input('next',{inputType:'insertText'});run('document.activeElement=null;');tick(600);assert.equal(run('rewrites'),0);
// Mixed language input remains stable even after long pauses on an English suffix.
run('document.activeElement=editor;');
input('和',{inputType:'insertText'});tick(10000);
input('和H',{inputType:'insertText'});tick(10000);
input('和HR',{inputType:'insertText'});tick(10000);
assert.equal(run('rewrites'),0);
run('editor.oncompositionstart();');
for(const text of ['和HRg','和HRgou','和HRgou tong'])input(text,{isComposing:true,inputType:'insertCompositionText'});
tick(10000);assert.equal(messages.at(-1).value,'和HR');
run('editor.oncompositionend();');input('和HR沟通',{isComposing:false,inputType:'insertFromComposition'});tick(10000);
assert.equal(messages.at(-1).value,'和HR沟通');assert.equal(run('rewrites'),0);
input('和HR沟通，11月',{inputType:'insertText'});tick(10000);
run('editor.oncompositionstart();');input('和HR沟通，11月kai hui',{isComposing:true,inputType:'insertCompositionText'});tick(10000);
assert.equal(messages.at(-1).value,'和HR沟通，11月');
run('editor.oncompositionend();');input('和HR沟通，11月开会',{isComposing:false,inputType:'insertFromComposition'});tick(10000);
assert.equal(messages.at(-1).value,'和HR沟通，11月开会');assert.equal(run('rewrites'),0);
// Raw Markdown composition uses the same guards and never renders.
run("sourceMode=true;$('sourceEditor').oncompositionstart();$('sourceEditor').value='pin yin';$('sourceEditor').oninput({isComposing:true});");
const count=messages.length;tick(1000);assert.equal(messages.length,count);
run("$('sourceEditor').oncompositionend();$('sourceEditor').value='**抖音开店**';$('sourceEditor').oninput({inputType:'insertFromComposition',isComposing:false});");tick(1000);
assert.equal(messages.at(-1).value,'**抖音开店**');assert.equal(run('rewrites'),0);
console.log('PASS: IME event order, preedit exclusion, consecutive Chinese phrases, stable DOM across pauses, HR and Chinese mixed input, numbers and punctuation, raw Markdown input');
