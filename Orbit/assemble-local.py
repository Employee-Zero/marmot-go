"""Assemble a local preview. Does not install, publish, or bundle model weights."""
from pathlib import Path as P
import sys, shutil, plistlib, subprocess as sp
name="Marmot Go"
src=P(sys.argv[1])/'Contents/Resources'
out=P(sys.argv[2])/(name+'.app')
c=out/'Contents'
r=c/'Resources'
if out.exists():sys.exit('Choose an empty preview directory')
for d in [r,c/'Helpers',c/'MacOS']:d.mkdir(parents=True,exist_ok=True)
for item in P('Orbit/Resources').glob('*.lproj'):
 shutil.copytree(item,r/item.name)
for f in ['LICENSE','CITATION.cff',src/'Assets.car']:
 shutil.copyfile(f,r/P(f).name)
shutil.copyfile('App/OmniLocal.icns',r/'OmniLocal.icns')
shutil.copytree('Sources/OmniKit/Resources/ANE',r/'Omni_OmniKit.bundle/ANE')
shutil.copytree('.build/release/swift-tokenizers_TokenizersFFI.bundle',r/'swift-tokenizers_TokenizersFFI.bundle')
shutil.copyfile(src/'mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib',r/'default.metallib')
(c/'MacOS/mlx.metallib').symlink_to('../Resources/default.metallib')
exe=c/'MacOS'/name
helper=c/'Helpers/omni'
shutil.copy2(src.parent/'Helpers/omni-pages',c/'Helpers/omni-pages')
for source,dest in [('OrbitDesktop',exe),('omni',helper)]:
 shutil.copyfile('.build/release/'+source,dest); dest.chmod(0o755)
info=plistlib.loads(P('App/Info.plist').read_bytes())
old=plistlib.loads((src.parent/'Info.plist').read_bytes())
if old.get('NSHumanReadableCopyright'):
 info['NSHumanReadableCopyright']=old['NSHumanReadableCopyright']
info.update(OmniLocalRevision=14, CFBundleExecutable=name,CFBundleIdentifier='io.hanxiao.omni',
 CFBundleName=name,CFBundleDisplayName=name,CFBundleIconFile='OmniLocal.icns',CFBundlePackageType='APPL',
 CFBundleDevelopmentRegion='en',CFBundleLocalizations=['en','zh-Hans'],CFBundleInfoDictionaryVersion='6.0',
 CFBundleShortVersionString='0.24.3',CFBundleVersion='24314',LSMinimumSystemVersion='26.0',
 NSPrincipalClass='NSApplication',LSApplicationCategoryType='public.app-category.productivity',
 NSPhotoLibraryUsageDescription='Search photos and videos by their content.',
 NSLocalNetworkUsageDescription='Find and connect to linked Macs on the local network.',
 NSAppleEventsUsageDescription='Open a matching recording in QuickTime Player at the right moment.')
for f in ['Desktop','Documents','Downloads']:
 info['NS'+f+'FolderUsageDescription']='Browse and search files you choose in '+f+'.'
(c/'Info.plist').write_bytes(plistlib.dumps(info))
signer=P(sys.argv[3]).read_text().strip()
for dest,options in [(helper,[]),(out,['--entitlements','App/Omni.entitlements'])]:
 sp.run(['codesign','-f','-s',signer,'--options','runtime',*options,dest],check=True)
sp.run(['codesign','--verify','--deep','--strict','-R=identifier "io.hanxiao.omni" and certificate leaf = H"'+signer+'"',out],check=True)
print(out.resolve())
