"""Assemble a local preview. Does not install, publish, or bundle model weights."""
from pathlib import Path as P
import sys, shutil, plistlib, subprocess as sp
name="AI Finder & Spotlight"
src=P(sys.argv[1])/'Contents/Resources'
out=P(sys.argv[2])/(name+'.app')
c=out/'Contents'
r=c/'Resources'
if out.exists():sys.exit('Choose an empty preview directory')
for d in [r,c/'Helpers',c/'MacOS']:d.mkdir(parents=True,exist_ok=True)
for item in P('Orbit/Resources').glob('*.lproj'):
 shutil.copytree(item,r/item.name)
for f in ['App/Orbit.icns','LICENSE','CITATION.cff',src/'Assets.car']:
 shutil.copyfile(f,r/P(f).name)
shutil.copytree('Sources/OmniKit/Resources/ANE',r/'Omni_OmniKit.bundle/ANE')
shutil.copytree('.build/release/swift-tokenizers_TokenizersFFI.bundle',r/'swift-tokenizers_TokenizersFFI.bundle')
shutil.copyfile(src/'mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib',r/'default.metallib')
(c/'MacOS/mlx.metallib').symlink_to('../Resources/default.metallib')
exe=c/'MacOS'/name
helper=c/'Helpers/ai-finder-cli'
for source,dest in [('OrbitDesktop',exe),('omni',helper)]:
 shutil.copyfile('.build/release/'+source,dest); dest.chmod(0o755)
info=plistlib.loads(P('App/Info.plist').read_bytes())
info.update(CFBundleExecutable=name,CFBundleIdentifier='app.aifinderspotlight.mac',
 CFBundleName=name,CFBundleDisplayName=name,CFBundleIconFile='Orbit.icns',CFBundlePackageType='APPL',
 CFBundleDevelopmentRegion='en',CFBundleLocalizations=['en','zh-Hans'],CFBundleInfoDictionaryVersion='6.0',
 CFBundleShortVersionString='0.1.0',CFBundleVersion='1',LSMinimumSystemVersion='26.0',
 NSPrincipalClass='NSApplication',LSApplicationCategoryType='public.app-category.productivity',
 NSPhotoLibraryUsageDescription='Search photos and videos by their content.',
 NSLocalNetworkUsageDescription='Find and connect to linked Macs on the local network.',
 NSAppleEventsUsageDescription='Open a matching recording in QuickTime Player at the right moment.')
for f in ['Desktop','Documents','Downloads']:
 info['NS'+f+'FolderUsageDescription']='Browse and search files you choose in '+f+'.'
(c/'Info.plist').write_bytes(plistlib.dumps(info))
sp.run(['codesign','-f','-s','-',helper],check=True)
sp.run(['codesign','-f','-s','-','--entitlements','App/Omni.entitlements',out],check=True)
sp.run(['codesign','--verify','--deep','--strict',out],check=True)
print(out.resolve())
