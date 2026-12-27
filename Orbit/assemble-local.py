"""Assemble a local preview. Does not install, publish, or bundle model weights."""
from pathlib import Path as P
import re, sys, shutil, plistlib, subprocess as sp
name="Marmot Go"
src=P(sys.argv[1])/'Contents/Resources'
out=P(sys.argv[2])/(name+'.app')
c=out/'Contents'
r=c/'Resources'
if out.exists():sys.exit('Choose an empty preview directory')
for d in [r,c/'Helpers',c/'MacOS']:d.mkdir(parents=True,exist_ok=True)
for item in P('Orbit/Resources').glob('*.lproj'):
 shutil.copytree(item,r/item.name)
for f in ['LICENSE','NOTICE','THIRD-PARTY-NOTICES.txt','CITATION.cff',src/'Assets.car']:
 shutil.copyfile(f,r/P(f).name)
shutil.copyfile('App/OmniLocal.icns',r/'OmniLocal.icns')
shutil.copytree('Sources/OmniKit/Resources/ANE',r/'Omni_OmniKit.bundle/ANE')
shutil.copytree('.build/release/swift-tokenizers_TokenizersFFI.bundle',r/'swift-tokenizers_TokenizersFFI.bundle')
metal = src/'default.metallib'
if not metal.is_file(): metal = src/'mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib'
shutil.copyfile(metal,r/'default.metallib')
(c/'MacOS/mlx.metallib').symlink_to('../Resources/default.metallib')
exe=c/'MacOS'/name
helper=c/'Helpers/omni'
pages=c/'Helpers/omni-pages'
for source,dest in [('OrbitDesktop',exe),('omni',helper),('omni-pages',pages)]:
 shutil.copyfile('.build/release/'+source,dest); dest.chmod(0o755)
# Strip linker debug notes, including absolute paths to object files, before signing.
for executable in (exe, helper, pages):
 sp.run(["xcrun","strip","-S",executable],check=True)
info=plistlib.loads(P('App/Info.plist').read_bytes())
old=plistlib.loads((src.parent/'Info.plist').read_bytes())
if old.get('NSHumanReadableCopyright'):
 info['NSHumanReadableCopyright']=old['NSHumanReadableCopyright']
config=P('project.yml').read_text()
version=re.search(r'MARKETING_VERSION: "([^"]+)"',config)[1]
if not re.fullmatch(r'(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}',version): sys.exit('Expected a stable SemVer')
build=re.search(r'CURRENT_PROJECT_VERSION: "([0-9]+)"',config)[1]
identifier=re.search(r'PRODUCT_BUNDLE_IDENTIFIER: (\S+)',config)[1]
info.update(CFBundleExecutable=name,CFBundleIdentifier=identifier,
 CFBundleName=name,CFBundleDisplayName=name,CFBundleIconFile='OmniLocal.icns',CFBundlePackageType='APPL',
 CFBundleDevelopmentRegion='en',CFBundleLocalizations=['en','zh-Hans'],CFBundleInfoDictionaryVersion='6.0',
 CFBundleShortVersionString=version,CFBundleVersion=build,LSMinimumSystemVersion='26.0',
 NSPrincipalClass='NSApplication',LSApplicationCategoryType='public.app-category.productivity',
 NSPhotoLibraryUsageDescription='Search photos and videos by their content.',
 NSLocalNetworkUsageDescription='Find and connect to linked Macs on the local network.',
 NSAppleEventsUsageDescription='Open a matching recording in QuickTime Player at the right moment.')
for f in ['Desktop','Documents','Downloads']:
 info['NS'+f+'FolderUsageDescription']='Browse and search files you choose in '+f+'.'
(c/'Info.plist').write_bytes(plistlib.dumps(info))
signer=P(sys.argv[3]).read_text().strip()
for dest,options in [(helper,[]),(pages,[]),(out,['--entitlements','App/Omni.entitlements'])]:
 sp.run(['codesign','-f','-s',signer,'--options','runtime',*options,dest],check=True)
requirement = 'identifier "' + identifier + '"'
if signer != '-':
 requirement += ' and certificate leaf = H"' + signer + '"'
sp.run(['codesign','--verify','--deep','--strict','-R=' + requirement,out],check=True)
print(out.resolve())
