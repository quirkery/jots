import Cocoa
import WebKit

final class EditorRegression: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let web: WKWebView

    init(editorURL: URL) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 420, height: 320), configuration: configuration)
        super.init()
        configuration.userContentController.add(self, name: "app")
        web.navigationDelegate = self
        web.loadFileURL(editorURL, allowingReadAccessTo: editorURL.deletingLastPathComponent())
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript(#"""
        (() => {
          const check = (result, message) => { if (!result) throw new Error(message + ': ' + editor?.innerHTML); };
          const open = (text='') => {
            loadNote(text,'regression.md');
            document.querySelector('.card-content').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));
          };
          const type = text => {
            for(const char of text){
              document.execCommand(char==='\n'?'insertParagraph':'insertText',false,char==='\n'?null:char);
            }
          };
          const key = key => editor.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}));
          const caret = (node,offset) => getSelection().collapse(node,offset);

          open();
          type('**粗体*');
          check(!editor.querySelector('strong'),'incomplete bold stays editable');
          type('*');
          check(editor.querySelector('strong')?.textContent==='粗体','the final keystroke renders bold in the editor');
          undoEdit();
          check(editor.textContent==='**粗体*','undo restores incomplete Markdown');
          undoEdit(true);
          type('尾');
          check(editor.querySelector('strong')?.textContent==='粗体'&&documentSource()==='**粗体**尾','typing resumes outside bold');
          finish();
          check(document.querySelector('.card-content').textContent==='粗体尾','finishing saves the inline result');

          open();
          type('**粗体**');
          check(!key('Backspace')&&documentSource()==='**粗体*'&&editor.textContent.includes('粗体'),'Backspace deletes the last Markdown delimiter');
          undoEdit();
          check(documentSource()==='**粗体**'&&editor.querySelector('strong')?.textContent==='粗体','undo restores the delimiter');
          undoEdit(true);
          check(documentSource()==='**粗体*','redo removes the same delimiter');
          type('*');
          check(editor.querySelector('strong')?.textContent==='粗体','retyping the delimiter restores formatting');
          key('Backspace');
          if(key('Backspace'))document.execCommand('delete');
          check(documentSource()==='**粗体','a second Backspace removes the other asterisk');

          open('前 __粗体__ 后');
          let formatted=editor.querySelector('strong').firstChild;
          caret(formatted,formatted.length);
          check(!key('Backspace')&&documentSource()==='前 __粗体_ 后','clicking the formatted text boundary preserves the original underscore syntax');
          open('**粗体**尾巴');
          caret(editor.querySelector('strong').nextSibling,0);
          check(!key('Backspace')&&documentSource()==='**粗体*尾巴','deletion at the start of following text preserves both visible runs');
          open('前 **粗体** 后');
          formatted=editor.querySelector('strong').firstChild;
          caret(formatted,0);
          check(!key('Delete')&&documentSource()==='前 *粗体** 后','Forward Delete removes the first opening delimiter');
          open('**粗体**');
          formatted=editor.querySelector('strong').firstChild;
          caret(formatted,1);
          if(key('Backspace'))document.execCommand('delete');
          check(documentSource()==='**体**','Backspace in the middle still deletes the underlying text');

          open('**一**\n\n两');
          const second=editor.lastElementChild.firstChild;
          caret(second,0);
          type('**');
          caret(second,second.length);
          type('*');
          formatted=editor.querySelector('strong').firstChild;
          caret(formatted,formatted.length);
          check(!key('Backspace')&&documentSource()==='**一*\n\n**两*','unfinished Markdown in another paragraph does not disrupt delimiter deletion');

          for(const [before,after,selector] of [
            ['***斜粗***','***斜粗**','strong'],
            ['*斜体*','*斜体','em'],
            ['~~删除线~~','~~删除线~','del'],
            ['`代码`','`代码','code'],
          ]){
            open(before);
            const inline=editor.querySelector(selector);
            getSelection().selectAllChildren(inline);getSelection().collapseToEnd();
            const removed=!editor.dispatchEvent(new InputEvent('beforeinput',{inputType:'deleteContentBackward',bubbles:true,cancelable:true}));
            check(removed&&documentSource()===after,'native delete input maps to the Markdown delimiter');
          }

          open();
          type('第一行\n# 标题');
          check(editor.querySelector('h1')?.textContent==='标题'&&documentSource()==='第一行\n# 标题','headings render on new lines');
          type('\n正文');
          check(editor.querySelector('h1')?.textContent==='标题'&&documentSource().endsWith('\n\n正文'),'Enter leaves the heading');

          open();
          type('- [ ] 待办');
          check(editor.querySelector('li input[type=checkbox]')&&!editor.querySelector('.live-preview'),'task renders in place');
          check(documentSource()==='- [ ] 待办','task round-trips to Markdown');

          open();
          type('```\na\n``');
          check(!editor.querySelector('pre'),'an open fence remains editable');
          type('`');
          check(editor.querySelector('pre code')?.textContent==='a','a closing fence renders one code block');
          type('后续');
          check(documentSource()==='```\na\n```\n\n后续','typing resumes outside the code block');

          open();
          type('***强调***');
          check(editor.querySelector('em strong, strong em')&&!editor.querySelector('hr'),'three opening asterisks do not prematurely render a divider');

          open();
          document.execCommand('insertText',false,'| 名称 | 内容 |\n| --- | --- |\n| 随手记 | 便签 |');
          check(editor.querySelector('table tbody td')?.textContent==='随手记','pasted Markdown table renders in place');

          open();
          type('[链接](https://example.com)后续');
          check(editor.querySelector('a')?.getAttribute('href')==='https://example.com'&&
            documentSource()==='[链接](https://example.com)后续','links render without capturing following text');

          open('普通 ');
          const paragraph=editor.firstElementChild;
          type('和HR');
          editor.dispatchEvent(new CompositionEvent('compositionstart',{bubbles:true}));
          check(composing,'WebKit delivers compositionstart to the editor');
          type('沟通');
          check(editor.firstElementChild===paragraph&&!documentSource().includes('沟通'),'composition leaves the editable nodes and saved source alone');
          editor.dispatchEvent(new CompositionEvent('compositionend',{bubbles:true}));
          type('。');
          check(editor.firstElementChild===paragraph&&documentSource().includes('和HR沟通。'),'committed mixed-language input preserves the paragraph');

          open();
          editor.dispatchEvent(new CompositionEvent('compositionstart',{bubbles:true}));
          type('**中文**');
          check(!editor.querySelector('strong')&&!documentSource(),'preedit markup is neither rendered nor saved');
          editor.dispatchEvent(new CompositionEvent('compositionend',{bubbles:true}));
          editor.dispatchEvent(new InputEvent('input',{inputType:'insertFromComposition',bubbles:true}));
          check(editor.querySelector('strong')?.textContent==='中文'&&documentSource()==='**中文**','committed composition can render Markdown');
          return 'PASS: WebKit keystrokes, inline Markdown, delimiter deletion, caret, undo, source round-trip, and composition';
        })()
        """#) { result, error in
            if let error {
                fputs("\(error.localizedDescription)\n\(error)\n", stderr)
                exit(1)
            }
            print(result ?? "Missing test result")
            exit(result == nil ? 1 : 0)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let editorPath = CommandLine.arguments.dropFirst().first ?? "Source/Resources/editor.html"
let test = EditorRegression(editorURL: URL(fileURLWithPath: editorPath))
DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
    fputs("Timed out waiting for the WebKit editor\n", stderr)
    exit(1)
}
withExtendedLifetime(test) { app.run() }
