const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const html=fs.readFileSync(path.join(__dirname,'../Resources/editor.html'),'utf8');
const messages=[],elements={},commands=[],listeners={};
const element=()=>({value:'',textContent:'',innerHTML:'',dataset:{},style:{setProperty(){}},addEventListener(){},setAttribute(){}});
const document={getElementById(id){return elements[id]??=element();},addEventListener(type,handler){(listeners[type]??=[]).push(handler);},documentElement:{style:{setProperty(){}}},execCommand(command,unused,text){commands.push(command);const t=document.activeElement;if(t?.matches?.('textarea')&&command==='insertText'){t.value=t.value.slice(0,t.selectionStart)+(text||'')+t.value.slice(t.selectionEnd);t.selectionEnd=t.selectionStart+(text||'').length;t.selectionStart=t.selectionEnd;}return true;}};
const context={document,console,Node:{TEXT_NODE:3,ELEMENT_NODE:1},webkit:{messageHandlers:{app:{postMessage(m){messages.push(m);}}}},addEventListener(){},requestAnimationFrame(){},cancelAnimationFrame(){},setTimeout(){return 1;},clearTimeout(){},getSelection(){return {rangeCount:1,focusNode:{nodeType:1,closest(){return null;}}};}};
context.window=context;vm.createContext(context);
vm.runInContext(fs.readFileSync(path.join(__dirname,'../Resources/gfm.js'),'utf8'),context);
vm.runInContext(html.match(/<script>([\s\S]*?)<\/script>/)[1],context);
const run=code=>vm.runInContext(code,context);
function cut(text,start,end=start){context.args={text,start,end};return JSON.parse(JSON.stringify(run('lineCut(args.text,args.start,args.end)')));}
assert.deepEqual(cut('one\ntwo\nthree',5),{start:4,end:8,copy:'two\n'});
assert.deepEqual(cut('one\ntwo',6),{start:3,end:7,copy:'two\n'});
assert.deepEqual(cut('\none',0),{start:0,end:1,copy:'\n'});
assert.deepEqual(cut('one\n',4),{start:3,end:4,copy:'\n'});
assert.deepEqual(cut('和HR沟通',3),{start:0,end:5,copy:'和HR沟通\n'});
assert.deepEqual(cut('abcdef',2,4),{start:2,end:4,copy:'cd'});
assert.equal(run("indentLines('a\\nb',0,3).replacement"),'  a\n  b');
assert.equal(run("indentLines('  a\\n b',0,6,true).replacement"),'a\nb');
assert.equal(run("indentLines('\\na',0,0).replacement"),'  ');
// Verify browser placeholder BRs and nested block wrappers do not double newlines.
run(`function el(tag,children=[]){return {nodeType:1,tagName:tag,childNodes:children,getAttribute(){return '';},classList:{contains(){return false;}}};}function txt(value){return {nodeType:3,nodeValue:value};}`);
assert.equal(run("markdown(el('P',[el('BR')]))"),'\n');
assert.equal(run("markdown(el('DIV',[el('P',[txt('one')])]))"),'one\n');
assert.equal(run("sourceOf({childNodes:[el('P',[txt('one')]),el('P',[el('BR')]),el('P',[txt('two')])]})"),'one\n\ntwo');
assert.equal(run("sourceOf({childNodes:[txt('one'),el('DIV',[txt('two')]),el('DIV',[txt('three')])]})"),'one\ntwo\nthree');
assert.match(run("render('one\\n\\ntwo')"),/>one<\/p><p [^>]*>two<\/p>/);
assert.ok(!html.includes('class="appmark" src='));assert.ok(!html.includes('<h1>随手记</h1>'));
assert.ok(!html.includes('id="fullscreenButton"'));
// Forward Delete is explicit; Backspace retains the platform's backward-delete behavior.
context.ev={key:'Delete',preventDefault(){this.prevented=true;}};run('sourceMode=false;handleEditingKey(ev,null)');assert.equal(commands.at(-1),'forwardDelete');assert.ok(context.ev.prevented);
context.ev={key:'Backspace'};assert.equal(run('handleEditingKey(ev,null)'),false);
// Raw source cut waits for clipboard success, removes exactly one logical line,
// and leaves text untouched on failure or if another edit arrived meanwhile.
const field=elements.sourceEditor;field.matches=()=>true;field.focus=()=>{document.activeElement=field;};field.setSelectionRange=(a,b)=>{field.selectionStart=a;field.selectionEnd=b;};document.activeElement=field;
run('sourceMode=true;');field.value='one\n和HR沟通\nthree';field.setSelectionRange(6,6);run('cutText()');let message=messages.at(-1);assert.equal(message.type,'cutClipboard');assert.equal(message.value.text,'和HR沟通\n');assert.equal(field.value,'one\n和HR沟通\nthree');context.code=message.value.id;run('completeCut(code,true)');assert.equal(field.value,'one\nthree');
field.setSelectionRange(2,2);run('cutText()');context.code=messages.at(-1).value.id;run('completeCut(code,false)');assert.equal(field.value,'one\nthree');
run('cutText()');context.code=messages.at(-1).value.id;field.value='updated';run('completeCut(code,true)');assert.equal(field.value,'updated');
console.log('PASS: logical line cut, selected cut, indentation, blank paragraph serialization, Delete direction, clipboard failure and concurrent edits, compact header');
// Nested lists must survive finish-edit serialization and rendering.
assert.match(run("render('- 父项\\n  - 子项\\n    - 孙项\\n- 同级')"),/<ul[^>]*><li>父项<ul><li>子项<ul><li>孙项<\/li><\/ul><\/li><\/ul><\/li><li>同级<\/li><\/ul>/);
assert.match(run("render('3. 父项\\n   - [x] 子项\\n4. 同级')"),/<ol start="3"[^>]*><li>父项<ul[^>]*><li[^>]*><input type="checkbox" checked data-task-offset="\d+"[^>]*> 子项<\/li><\/ul><\/li><li>同级<\/li><\/ol>/);
assert.equal(run("markdown(el('UL',[el('LI',[txt('父项'),el('UL',[el('LI',[txt('子项'),el('UL',[el('LI',[txt('孙项')])])])])]),el('LI',[txt('同级')])]))"),'- 父项\n  - 子项\n    - 孙项\n- 同级\n');
assert.equal(run("markdown(el('UL',[el('LI',[txt('父项')]),el('UL',[el('LI',[txt('子项')])]),el('LI',[txt('同级')])]))"),'- 父项\n  - 子项\n- 同级\n');
console.log('PASS: nested list rendering, mixed ordered/task lists, nested DOM serialization, WebKit sibling lists, GFM list structure');

// Card markers only split at the document root, and saving preserves their original line endings.
const marker = '<!-- jots:card -->';
const fence = '```';
const protectedMarkers = [
  'heading\n---\n\n' + fence + '\n' + marker + '\n' + fence,
  '> ' + marker,
  '    ' + marker,
  '文字 ' + marker,
  '<!--\n' + marker + '\n-->'
];
const documentSource = protectedMarkers.join('\n\n') + '\r\n' + marker + '\r\n- [ ] 同名\r\n  - [X] 同名\r\n- [ ] 同名';
context.input = documentSource;
assert.equal(run('updateBlocks(input); blocks.length'), 2);
assert.equal(run('documentSource()'), documentSource);
assert.match(run("render('标题\\n---\\n\\n---')"), /<h2[^>]*>标题<\/h2><hr\b/);
const offsets = Array.from(run('render(blocks[1],1)').matchAll(/data-task-offset="(\d+)"/g), match => Number(match[1]));
assert.equal(offsets.length, 3);
context.offsets = offsets;
const toggled = run('blocks[1]=taskUpdate(blocks[1],offsets[1],false); documentSource()');
assert.equal(toggled, documentSource.replace('[X]', '[ ]'));
assert.equal(run('taskUpdate(blocks[1],0,true)'), run('blocks[1]'));
assert.equal(run('folded=new Set([1]); moveBlock(1,0); [...folded][0]'), 0);

context.fixtureMarkdown = '| Name | Value |\n| :--- | ---: |\n| a \\| b | ~~old~~ |\n\nwww.example.com\n\n[x][site]\n\n[^fn]\n\n[^fn]: 脚注';
context.definitions = '[site]: https://example.com';
const rendered = run('updateBlocks(fixtureMarkdown + cardSeparator + definitions); render(blocks[0],0)');
assert.match(rendered, /<th align="right">Value<\/th>/);
assert.match(rendered, /a \| b/);
assert.match(rendered, /<del>old<\/del>/);
assert.match(rendered, /href="http:\/\/www.example.com"/);
assert.match(rendered, /href="https:\/\/example.com" data-reference="site"/);
assert.match(rendered, /data-footnotes/);
assert.doesNotMatch(run("render('<script>alert(1)</script>')"), /<script>/);
console.log('PASS: GFM syntax, top-level card boundaries, round-trip separators, exact nested task toggle, folded card reorder');

context.edgeMarker = marker + '\nFirst\n' + marker;
assert.equal(run('updateBlocks(edgeMarker); documentSource()'), context.edgeMarker);
assert.equal(run('moveBlock(1,0); jotsMarkdown.split(documentSource()).cards.length'), 3);
context.oldMac = 'first\r' + marker + '\rsecond';
assert.equal(run('updateBlocks(oldMac); blocks.length'), 2);
assert.equal(run('documentSource()'), context.oldMac);

context.dividerSource='前\n\n'+marker+'\n\n后';
assert.equal(run('isCardDividerAt(dividerSource, 3)'),true);
assert.equal(run('isCardDividerAt(dividerSource, 4)'),false);
assert.equal(run("isCardDividerAt('\x60\x60\x60\\n'+dividerSource+'\\n\x60\x60\x60', 7)"),false);
assert.match(run('render(dividerSource, 0, true)'), /class="card-marker".*?contenteditable="false"/);
assert.doesNotMatch(run('render(dividerSource, 0)'), /card-marker/);
context.portableLayout='\uFEFF---\r\ntitle: Notes\r\n---\r\n<!-- jots:card first folded height=180 -->\r\n'
 + '# 第一张\r\n\r\n<!-- jots:card folded height=240 -->\r\n\r\n- [ ] 随手记';
assert.equal(run('updateBlocks(portableLayout); documentSource()'),context.portableLayout);
assert.equal(run('folded.has(0)&&folded.has(1)&&cardHeights.get(0)===180&&cardHeights.get(1)===240'),true);
assert.equal(run('moveBlock(1,0); updateBlocks(documentSource()); cardHeights.get(0)'),240);
assert.equal(run('cardHeights.get(1)'),180);
const adjacentTags='---\r\ntitle: Notes\r\n---\r\n<!-- jots:card first folded -->\r\n<!-- jots:card height=240 -->\r\n第二张';
context.adjacentTags=adjacentTags;
assert.equal(run('updateBlocks(adjacentTags); documentSource()'),adjacentTags);
context.onlySecondTag='第一张\n\n<!-- jots:card height=240 -->\n\n第二张';
assert.equal(run('updateBlocks(onlySecondTag); documentSource()'),context.onlySecondTag);
context.tagInFence='```md\n<!-- jots:card folded height=240 -->\n```';
assert.equal(run('updateBlocks(tagInFence); blocks.length'),1);
assert.equal(run('cardHeights.size'),0);
context.indentedFirstTag='    <!-- jots:card first folded -->\n    原样保留';
assert.equal(run('updateBlocks(indentedFirstTag); documentSource()'),context.indentedFirstTag);
assert.equal(run('folded.size'),0);
assert.equal(run('updateBlocks(dividerSource); cardHeights=new Map([[1,240]]); updateBlocks("新"+cardSeparator+documentSource()); cardHeights.get(2)'),240);
context.markdownRule='---\n\n- 普通列表\n\n'+marker+'\n\n---\n\n正文';
assert.equal(run('updateBlocks(markdownRule); blocks.length'),2);

// A caret at the edge of the editor must not insert extra blank lines into undo history.
const marked = run(`editorSnapshot={spans:[{before:'',raw:'[x][site]',html:'original'}],trailing:'\\n\\n[site]: https://example.com\\n'};
sourceOf({childNodes:[
  {dataset:{sourceSpan:'0'},outerHTML:'original'},
  txt(CARET)
]});`);
assert.equal(marked.replace('\uE000',''), '[x][site]\n\n[site]: https://example.com\n');

// Viewing source and returning to preview neither re-enters editing nor saves unchanged text.
context.rawSource = '- [ ] 待办\r\n';
run('editor=null; active=-1; sourceMode=false; updateBlocks(rawSource); draw=()=>setEditingUI(false)');
const savesBeforeToggle = messages.filter(message => message.type === 'save').length;
run('toggleSource()');
assert.equal(field.value, context.rawSource);
assert.equal(run('sourceMode'), true);
run('toggleSource()');
assert.equal(run('sourceMode'), false);
assert.equal(run('editor'), null);
assert.equal(messages.filter(message => message.type === 'save').length, savesBeforeToggle);
run('toggleSource(); $("sourceEditor").value="- [x] 待办"; toggleSource()');
assert.equal(run('documentSource()'), '- [x] 待办');
assert.equal(messages.at(-1).value, '- [x] 待办');
console.log('PASS: direct source toggle, browsing on return, and latest source flushed before preview');

run('loadNote(dividerSource,"legacy.md","legacy",[1],4,{"1":240})');
assert.equal(messages.at(-1).type,'migrateCardLayout');
assert.match(messages.at(-1).value,/<!-- jots:card folded height=240 -->/);
const migrationCount=messages.filter(message=>message.type==='migrateCardLayout').length;
run('loadNote(portableLayout,"portable.md","portable",[],4,{"0":300})');
assert.equal(messages.filter(message=>message.type==='migrateCardLayout').length,migrationCount);
assert.equal(run('cardHeights.get(0)'),180);
run('toggleSource(); $("sourceEditor").value=$("sourceEditor").value.replace("folded height=240","height=260"); toggleSource()');
assert.equal(run('folded.has(1)'),false);
assert.equal(run('cardHeights.get(1)'),260);
console.log('PASS: portable card tags, legacy migration, front matter, CRLF, and raw layout edits');

context.colored='\uFEFF---\r\ntitle: Notes\r\n---\r\n<!-- jots:card fg=#123ABC first bg=#F5E5AD -->\r\n'
 + '# 第一张\r\n\r\n<!-- jots:card folded height=240 bg=#b8d9f0 -->\r\n\r\n- [ ] 第二张';
assert.equal(run('updateBlocks(colored); documentSource()'),context.colored);
assert.equal(run('currentNote.layoutInFile&&cardColors.get(0).fg==="#123ABC"&&cardColors.get(1).bg==="#b8d9f0"'),true);
assert.match(run('moveBlock(1,0); documentSource()'),/<!-- jots:card first folded height=240 bg=#b8d9f0 -->/);
assert.match(run('documentSource()'),/<!-- jots:card bg=#F5E5AD fg=#123ABC -->/);
assert.equal(run('updateBlocks(colored); cardColors.delete(0); documentSource().includes("#123ABC")'),false);
context.coloredFence=fence+'md\n<!-- jots:card bg=#ffffff -->\n'+fence;
assert.equal(run('updateBlocks(coloredFence); blocks.length===1&&cardColors.size===0'),true);
console.log('PASS: independent card colors, portable tags, reset, reorder, and fenced markers');

const scroller={scrollTop:20,scrollHeight:300,clientHeight:100};
let pageScroll=0;
context.scrollBy=(_x,y)=>{pageScroll+=y;};
function wheel(timeStamp,deltaY){
 const event={timeStamp,deltaY,deltaX:0,deltaMode:0,target:{closest:selector=>selector.includes('.fixed-height')?scroller:null},preventDefault(){this.prevented=true;}};
 listeners.wheel[0](event);
 return !!event.prevented;
}
assert.equal(wheel(1,60),false);
scroller.scrollTop=200;
assert.equal(wheel(60,60),true);
assert.equal(wheel(90,60),true);
assert.equal(pageScroll,0);
assert.equal(wheel(350,60),true);
assert.equal(pageScroll,60);
console.log('PASS: a wheel burst stays inside its card; a fresh burst at the edge scrolls the page');

const progressStyle={};
context.progressTrack={style:{setProperty(key,value){progressStyle[key]=value;}}};
context.progressScroller={clientHeight:100,scrollHeight:400,scrollTop:150};
run('updateScrollProgress(progressScroller,progressTrack)');
assert.equal(context.progressTrack.hidden,false);
assert.equal(progressStyle['--progress-start'],'37.5%');
assert.equal(progressStyle['--progress-size'],'25%');
context.progressScroller.scrollHeight=100;
run('updateScrollProgress(progressScroller,progressTrack)');
assert.equal(context.progressTrack.hidden,true);

// Document boundaries are independent of Markdown syntax, including unclosed fences.
context.Option=class {constructor(text,value){Object.assign(this,{text,value});}};
elements.documentPicker.replaceChildren=()=>{};
context.files=[
 {name:'note.md',noteID:'/a/note.md',imageHost:'alpha',text:'[link]: https://example.com\n\n![A](same.png)\n\n'+marker+'\n\n```\nopen'},
 {name:'note.md',noteID:'/b/note.md',imageHost:'beta',text:'[link] ![B](same.png)\n\n'+marker+'\n\n正文'}
];
run('loadNotes(files,12)');
assert.equal(run('blocks.length'),4);
assert.match(run('render(blocks[0],0)'),/jots-image:\/\/alpha\/same.png/);
assert.match(run('render(blocks[2],2)'),/jots-image:\/\/beta\/same.png/);
assert.doesNotMatch(run('render(blocks[2],2)'),/example.com/);
run('moveBlock(1,2); folded.add(3); persistCardLayout(3)');
assert.equal(messages.at(-1).noteID,'/b/note.md');
assert.equal(messages.at(-1).revision,12);
assert.match(messages.at(-1).value,/jots:card folded/);
assert.doesNotMatch(messages.at(-1).value,/open/);
assert.equal(run('documentSource(notes[0])'),context.files[0].text);
console.log('PASS: independent file boundaries, references, local images, layout and save routing');

run('selectNote(notes[1]);toggleSource();$("sourceEditor").value="保存后关闭";changeFiles("closeFile")');
assert.equal(messages.at(-2).type,'save');
assert.equal(messages.at(-2).value,'保存后关闭');
assert.equal(messages.at(-1).type,'closeFile');
assert.equal(messages.at(-1).noteID,'/b/note.md');
assert.equal(messages.at(-1).revision,12);
run('loadNotes([],13);changeFiles("appendFiles")');
assert.equal(messages.at(-1).type,'appendFiles');
assert.equal(messages.at(-1).revision,13);
console.log('PASS: save before close and append from empty window');
