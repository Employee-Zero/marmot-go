"""Use the same SwiftUI.State wrapper with Command Line Tools and Xcode."""
import re, shutil
from pathlib import Path
target=Path('OrbitBuild')
if target.is_symlink(): raise RuntimeError('Unexpected symlink')
target.mkdir(exist_ok=True)
for old in target.rglob('*.swift'): old.unlink()
for src in Path('App').rglob('*.swift'):
    p=target/src.relative_to('App')
    p.parent.mkdir(parents=True,exist_ok=True)
    p.write_text(re.sub(r'@State\b','@OrbitState',src.read_text()))
(target/'Wrapper.swift').write_text('import SwiftUI\ntypealias OrbitState<Value> = SwiftUI.State<Value>\n')
shutil.copyfile('Sources/OmniCLI/AgentSkill.swift',target/'AgentSkill.swift')
