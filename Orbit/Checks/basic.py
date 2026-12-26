from pathlib import Path as P
import plistlib,subprocess as sp,shutil,tempfile
workspace=tempfile.TemporaryDirectory()
root=P(workspace.name)
test=(root/'demoCheck.app/Contents');bin=test/'MacOS';bin.mkdir(parents=True,exist_ok=True)
shutil.copytree('Orbit/Resources',test/'Resources',dirs_exist_ok=True)
(test/'Info.plist').write_bytes(plistlib.dumps(dict(CFBundleExecutable='test',CFBundleIdentifier='app.aifinderspotlight.scratch',CFBundleDevelopmentRegion='en',CFBundleLocalizations=['en','zh-Hans'])))
def read(file,start):
 s=P('App/'+file+'.swift').read_text()
 return s[s.index(start):].split('\n}',1)[0]+'\n}\n'
s='import Foundation\nimport SwiftUI\nimport Carbon\n'+read('Design','enum BrowserText')+read('OrbitNavigation','enum OrbitButton')+read('QuickSearch','struct Chord')+read('Launcher','struct Website')+read('Launcher','struct LaunchApp')
s+='''
let zh = CommandLine.arguments.last == "zh"
precondition(BrowserText.chinese == zh)
precondition(OrbitButton.up.label == (zh ? "上一级":"Enclosing Folder"))
precondition(BrowserText.ui("Add Website…") == (zh ? "添加网站…":"Add Website…"))
precondition(BrowserText.ui("Shortcut already in use. Choose another.") == (zh ? "快捷键已被占用，请换一个。":"Shortcut already in use. Choose another."))
for mask in 0..<64 {
 let shown = OrbitButton.allCases.filter{$0.visible(mask)}
 precondition(OrbitButton.width(mask) == CGFloat(shown.filter{$0.rawValue <= 4}.count)*32)
 for button in OrbitButton.allCases {
  precondition(button.visible(mask) != button.visible(mask ^ button.rawValue))
 }
}
precondition(OrbitButton.width(0) == 96 && OrbitButton.width(5) == 32 && OrbitButton.up.visible(5))
var site=Website()
site.name="测试";site.alias="demo";site.home="https://example.org/";site.search="https://example.org/?q={query}"
precondition(site.destination()?.host == "example.org")
precondition(site.destination("A & B")?.absoluteString == "https://example.org/?q=A%20%26%20B")
site.home="file:///tmp"
precondition(site.destination()==nil && site.name == "测试")
let names = LaunchApp.names(["Preview","备忘录"])
precondition(names.contains("preview") && names.contains("beiwanglu"))
print("PASS",zh ? "Chinese":"English","toolbar (64 states), launcher aliases, search URL, user data and validation messages")
'''
(root/'demoTest.swift').write_text(s)
sp.run(['swiftc',root/'demoTest.swift','-o',bin/'test'],check=True)
for lang in ['en','zh-Hans']:
 sp.run([bin/'test','-AppleLanguages','('+lang+')',lang[:2]],check=True)
