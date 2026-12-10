"""Generate a dependency-free iPad Xcode project from the Swift package sources."""
from pathlib import Path
import hashlib
root = Path(__file__).resolve().parent.parent

def uid(name):
    return hashlib.sha1(name.encode()).hexdigest()[:24].upper()

def ref(name):
    return uid(name)

objects = []
def add(name, fields):
    objects.append(f'{ref(name)} = {{ {fields} }};')

sources = sorted((root / 'Sources/DoudizhuApp').glob('*.swift'))
if not sources:
    raise SystemExit('App sources have not been created yet.')
for path in sources:
    key = str(path.relative_to(root))
    add(key, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{key}"; sourceTree = SOURCE_ROOT;')
    add('build:'+key, f'isa = PBXBuildFile; fileRef = {ref(key)};')
add('product', 'isa = PBXFileReference; explicitFileType = wrapper.application; path = Doudizhu.app; sourceTree = BUILT_PRODUCTS_DIR;')
add('frameworkBuild', f'isa = PBXBuildFile; productRef = {ref("coreProduct")};')
add('coreProduct', f'isa = XCSwiftPackageProductDependency; package = {ref("package")}; productName = DoudizhuCore;')
add('package', 'isa = XCLocalSwiftPackageReference; relativePath = .;')
add('sources', 'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (' + ','.join(ref('build:'+str(p.relative_to(root))) for p in sources) + '); runOnlyForDeploymentPostprocessing = 0;')
add('frameworks', f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({ref("frameworkBuild")}); runOnlyForDeploymentPostprocessing = 0;')
add('assets', 'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets/Assets.xcassets; sourceTree = SOURCE_ROOT;')
add('assetsBuild', f'isa = PBXBuildFile; fileRef = {ref("assets")};')
add('gaming', 'isa = PBXFileReference; lastKnownFileType = folder; path = Sources/DoudizhuApp/Resources/gaming; sourceTree = SOURCE_ROOT;')
add('cards', 'isa = PBXFileReference; lastKnownFileType = folder; path = Sources/DoudizhuApp/Resources/cards; sourceTree = SOURCE_ROOT;')
add('art', 'isa = PBXFileReference; lastKnownFileType = folder; path = Sources/DoudizhuApp/Resources/art; sourceTree = SOURCE_ROOT;')
add('cardsBuild', f'isa = PBXBuildFile; fileRef = {ref("cards")};')
add('artBuild', f'isa = PBXBuildFile; fileRef = {ref("art")};')
add('gamingBuild', f'isa = PBXBuildFile; fileRef = {ref("gaming")};')
add('resources', f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({ref("gamingBuild")},{ref("cardsBuild")},{ref("artBuild")},{ref("assetsBuild")}); runOnlyForDeploymentPostprocessing = 0;')
add('products', f'isa = PBXGroup; children = ({ref("product")}); name = Products; sourceTree = "<group>";')
add('mainGroup', 'isa = PBXGroup; children = (' + ','.join(ref(str(p.relative_to(root))) for p in sources) + f',{ref("products")},{ref("gaming")},{ref("cards")},{ref("art")},{ref("assets")}); sourceTree = "<group>";')
for mode in ['Debug', 'Release']:
    add('project'+mode, f'isa = XCBuildConfiguration; name = {mode}; buildSettings = {{ CLANG_ENABLE_MODULES = YES; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SWIFT_VERSION = 6.0; }};')
    add('app'+mode, f'''isa = XCBuildConfiguration; name = {mode}; buildSettings = {{
    PRODUCT_NAME = "$(TARGET_NAME)"; PRODUCT_BUNDLE_IDENTIFIER = com.family.doudizhu;
    SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0;
    TARGETED_DEVICE_FAMILY = 2; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
    SUPPORTS_MACCATALYST = NO; SWIFT_VERSION = 6.0; CODE_SIGN_STYLE = Automatic;
    INFOPLIST_FILE = Assets/Info.plist; GENERATE_INFOPLIST_FILE = NO; ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
    SWIFT_OPTIMIZATION_LEVEL = "{'-Onone' if mode == 'Debug' else '-O'}";
    }};''')
for prefix in ['project', 'app']:
    add(prefix+'Configs', f'isa = XCConfigurationList; buildConfigurations = ({ref(prefix+"Debug")},{ref(prefix+"Release")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
add('app', f'''isa = PBXNativeTarget; buildConfigurationList = {ref("appConfigs")};
    buildPhases = ({ref("sources")},{ref("frameworks")},{ref("resources")}); buildRules = (); dependencies = ();
    name = Doudizhu; productName = Doudizhu; productReference = {ref("product")};
    productType = "com.apple.product-type.application"; packageProductDependencies = ({ref("coreProduct")});''')
add('project', f'''isa = PBXProject; attributes = {{ LastUpgradeCheck = 1600; }};
    buildConfigurationList = {ref("projectConfigs")}; compatibilityVersion = "Xcode 14.0";
    developmentRegion = zh-Hans; knownRegions = ("zh-Hans",en,Base); mainGroup = {ref("mainGroup")};
    productRefGroup = {ref("products")}; projectDirPath = ""; projectRoot = "";
    packageReferences = ({ref("package")}); targets = ({ref("app")});''')
project = root / 'Doudizhu.xcodeproj'
project.mkdir(exist_ok=True)
(project / 'project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'+ '\n'.join(objects) + f'\n}}; rootObject = {ref("project")}; }}\n')
schemes = project / 'xcshareddata/xcschemes'
schemes.mkdir(parents=True, exist_ok=True)
reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ref("app")}" BuildableName="Doudizhu.app" BlueprintName="Doudizhu" ReferencedContainer="container:Doudizhu.xcodeproj"/>'
(schemes / 'Doudizhu.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{reference}</BuildActionEntry></BuildActionEntries></BuildAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
print('Generated Doudizhu.xcodeproj and shared iPad scheme')
