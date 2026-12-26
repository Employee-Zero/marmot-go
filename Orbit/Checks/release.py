"""Check the stable channel offline with the same Swift code the app uses."""
from pathlib import Path
import json, plistlib, re, subprocess, tempfile, sys
config = Path("project.yml").read_text()
v = re.search(r'MARKETING_VERSION: "([^"]+)"', config)[1]
assert re.fullmatch(r'(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}', v)
repo = "https://github.com/Employee-Zero/marmot-go"
def release(version, owner=repo, **kw):
    url = f"{owner}/releases/download/v{version}/Marmot-Go-{version}.dmg"
    return dict(dict(tag_name="v"+version, draft=False, prerelease=False,
                     assets=[dict(browser_download_url=url)]), **kw)
payload = [release("1.0.0"), release("1.10.0"), release("1.9.9"),release("1.11.0",prerelease=True),
           release("1.12.0",draft=True),release("1.13.0",assets=[]),release("1.14.0",repo+"-other"),
           release("1.15.0-rc.1"),release("2.0.0",tag_name="ocr-weights-v1"),release("1.03.0")]
swift = Path("App/Updater.swift").read_text().split("@MainActor enum Updater")[0]
swift += '''
let data = Data(#"%s"#.utf8)
let found = try MarmotRelease.newest(in: data, after: "1.0.0")
precondition(found == "1.10.0")
let none = try MarmotRelease.newest(in: data, after: "1.10.0")
precondition(none == nil)
let noReleases = try MarmotRelease.newest(in: Data("[]".utf8), after: "1.0.0")
precondition(noReleases == nil)
precondition(MarmotRelease.project.absoluteString == "%s")
precondition(MarmotRelease.feed.absoluteString == "https://api.github.com/repos/Employee-Zero/marmot-go/releases?per_page=100")
''' % (json.dumps(payload),repo)
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)/"main.swift"
    path.write_text(swift)
    subprocess.run(["swift",path],check=True)
if len(sys.argv) > 1:
    app = Path(sys.argv[1])
    c = app/"Contents"
    info = plistlib.loads((c/"Info.plist").read_bytes())
    assert info["CFBundleShortVersionString"] == v
    assert info["CFBundleVersion"] == re.search(r'CURRENT_PROJECT_VERSION: "([0-9]+)"',config)[1]
    assert info["CFBundleIdentifier"] == "com.github.employee-zero.marmot-go"
    assert info["CFBundleExecutable"] == info["CFBundleName"] == "Marmot Go"
    assert info["CFBundleDevelopmentRegion"] == "en"
    r = c/"Resources"
    assert (r/"OmniLocal.icns").read_bytes() == Path("App/OmniLocal.icns").read_bytes()
    for name in ["LICENSE","NOTICE","CITATION.cff","THIRD-PARTY-NOTICES.txt"]:
        assert (r/name).read_bytes() == Path(name).read_bytes()
    for lang in ["en","zh-Hans"]:
        loc = r/(lang+".lproj")
        names = json.loads(subprocess.check_output(["plutil","-convert","json","-o","-",loc/"InfoPlist.strings"]))
        assert names["CFBundleName"] == names["CFBundleDisplayName"] == "Marmot Go"
    assert not any(p.suffix in {".safetensors",".gguf",".sqlite"} or p.name=="launcher.json" for p in c.rglob("*"))
    for binary in [c/"MacOS"/"Marmot Go", c/"Helpers"/"omni", c/"Helpers"/"omni-pages"]:
        data = binary.read_bytes()
        for private_path in [Path.home(), Path.cwd()]:
            assert (str(private_path) + "/").encode() not in data, f"Build path embedded in {binary.name}"
    subprocess.run(["codesign","--verify","--deep","--strict",app],check=True)
print("PASS", v, "stable release selection, version and destination validation")
