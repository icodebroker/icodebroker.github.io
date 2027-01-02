# D:\UTILITY 앱의 publish\<앱>.exe를 zip으로 묶어 GitHub Releases에 올리고,
# 사이트 데이터(_data\releases.json, _data\thirdparty.json), 소개 페이지 파일, 아이콘 PNG를 만든다.
# Windows PowerShell 5.1 호환.
#
# 사용법:
#   powershell -ExecutionPolicy Bypass -File .\tools\Publish-Apps.ps1 -WhatIf          # 업로드 없이 zip만 만들고 내용 출력
#   powershell -ExecutionPolicy Bypass -File .\tools\Publish-Apps.ps1 -App BigEdit     # 앱 하나만
#   powershell -ExecutionPolicy Bypass -File .\tools\Publish-Apps.ps1 -App BigEdit -Force   # 같은 태그가 있으면 zip 덮어쓰기

param(
    [string]$App,
    [switch]$WhatIf,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$utilityRootPath       = 'D:\UTILITY'
$excludeNameList       = @('BigYoutubeSubtitle')
# exe가 여러 개인 앱. 모두 같은 zip에 넣는다(나머지 앱은 publish\<앱>.exe 하나).
$exeNameTable          = @{ 'BigChat' = @('BigChatServer', 'BigChatClient'); 'BigVideoStream' = @('BigVideoStreamServer', 'BigVideoStreamClient'); 'BigWebcam' = @('BigWebcamServer', 'BigWebcamClient'); 'BigOrca' = @('BigOrcaClient', 'BigOrcaServer', 'BigOrcaPtyHost', 'bigorca'); 'BigAtrium' = @('BigAtriumServer', 'BigAtriumClient', 'BigAtriumRuntime') }
# publish 바로 아래가 아니라 하위 폴더에 게시하는 exe (BigChat의 client2는 client1과 같은 시험용 사본).
$exeDirectoryTable     = @{ 'BigChatServer' = 'server\'; 'BigChatClient' = 'client1\' }
# GPL 구성 요소(libmpv)가 들어 있어 실행 파일 전체가 GPL-2.0-or-later인 앱. README·릴리스 노트의 조건이 다르고 zip에 GPL 전문을 넣는다.
$gplAppList            = @('BigPlayer', 'BigSubtitle')
# Atrium(AGPL)을 다시 구현해 프로그램 전체가 AGPL-3.0-or-later인 앱. zip에 앱 폴더의 LICENSE·NOTICE·고지·설치 안내를 넣는다.
$agplAppList           = @('BigAtrium')
$gplLicenseFilePath    = Join-Path $PSScriptRoot 'licenses\GPL-2.0-LICENSE.txt'
# BigRailway 내장 데이터는 OpenStreetMap(ODbL) 파생 데이터베이스라 zip에 데이터 파일(DATA\)과 ODbL 전문을 넣는다.
$odblLicenseFilePath   = Join-Path $PSScriptRoot 'licenses\ODbL-1.0-LICENSE.txt'
$railwayDataFilePath   = Join-Path $utilityRootPath 'BigRailway\BigRailwayLibrary\DATA\railway-data.json'
$repository            = 'icodebroker/icodebroker.github.io'
$siteUrl               = 'https://devlack.com'
$nugetPackageRootPath  = 'D:\NugetPackages'
# BigImageConvert에 내장한 libvips(NetVips.Native.win-x64)는 LGPL이라 zip에 LGPL-3.0 전문과 패키지의 구성 요소 고지를 넣는다.
$lgplLicenseFilePath   = Join-Path $PSScriptRoot 'licenses\LGPL-3.0-LICENSE.txt'
$libvipsNoticeFilePath = Join-Path $nugetPackageRootPath 'netvips.native.win-x64\8.18.8\THIRD-PARTY-NOTICES.md'
# BigOCR에 들어가는 OpenCvSharp4.runtime.win의 opencv_videoio_ffmpeg는 FFmpeg LGPL-2.1 빌드라 zip에 LGPL-2.1 전문을 넣고, ONNX Runtime 구성 요소 고지도 넣는다.
$lgpl21LicenseFilePath = Join-Path $PSScriptRoot 'licenses\LGPL-2.1-LICENSE.txt'
$onnxNoticeFilePath    = Join-Path $nugetPackageRootPath 'microsoft.ml.onnxruntime\1.32.0\ThirdPartyNotices.txt'
$siteRootPath          = Split-Path -Parent $PSScriptRoot
$releaseFilePath       = Join-Path $siteRootPath '_data\releases.json'
$thirdPartyFilePath    = Join-Path $siteRootPath '_data\thirdparty.json'
$workDirectoryPath     = Join-Path $env:TEMP 'IcodebrokerPublish'
$utf8NoBom             = New-Object System.Text.UTF8Encoding $false
$utf8Bom               = New-Object System.Text.UTF8Encoding $true

$ghPath = 'gh'

if(-not (Get-Command gh -ErrorAction SilentlyContinue))
{
    $ghPath = 'C:\Program Files\GitHub CLI\gh.exe'
}

#region 공통 함수

function Invoke-Gh([string[]]$argumentList)
{
    # PS 5.1에서 네이티브 명령의 stderr가 Stop 설정과 만나 예외가 되지 않게 잠시 Continue로 둔다.
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'

    $output = & $ghPath @argumentList 2>&1 | Out-String

    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previous

    return [pscustomobject]@{ ExitCode = $exitCode; Output = $output }
}

function Read-JsonTable([string]$path)
{
    $table = [ordered]@{}

    if(Test-Path $path)
    {
        $object = [System.IO.File]::ReadAllText($path, $utf8NoBom) | ConvertFrom-Json

        foreach($property in $object.PSObject.Properties)
        {
            $table[$property.Name] = $property.Value
        }
    }

    return $table
}

function Write-JsonTable([string]$path, $table)
{
    $sorted = [ordered]@{}

    foreach($key in ($table.Keys | Sort-Object))
    {
        $sorted[$key] = $table[$key]
    }

    $json = $sorted | ConvertTo-Json -Depth 6

    [System.IO.File]::WriteAllText($path, $json + "`n", $utf8NoBom)
}

function Get-PackageLicense([string]$name, [string]$version)
{
    $overrideTable = @{
        'Newtonsoft.Json'                  = 'MIT'
        'Interop.UIAutomationClient'       = 'MIT'
        'FFmpeg.AutoGen'                   = 'MIT'
        'BitMiracle.LibTiff.NET'           = 'BSD-3-Clause'
        'XmpCore'                          = 'BSD-3-Clause'
        'SQLite'                           = 'Public domain'
        'RtfPipe'                          = 'MIT'
        'Whisper.net'                      = 'MIT'
        'Microsoft.Web.WebView2'           = 'BSD-3-Clause'
        'OpenTK.GLWpfControl'              = 'MIT'
        'OpenTK.redist.glfw'               = 'Zlib'
        'Microsoft.ML.OnnxRuntime'         = 'MIT'
        'Microsoft.ML.OnnxRuntime.Managed' = 'MIT'
        'ParagonClipper'                   = 'BSL-1.0'
        'CI.Microsoft.Terminal.Wpf'        = 'MIT'
        # 아래 둘은 nuspec이 license type="file"이라 licenseUrl이 aka.ms/deprecateLicenseUrl로만 나온다 (패키지의 license.txt·LICENSE).
        'BruTile'                          = 'Apache-2.0'
        'GeographicLib.NET'                = 'MIT'
        # json-everything(BigMCP)은 nuspec license type="file"이 OSMFEULA.txt다. 소스는 MIT, 바이너리 재배포는 MIT 고지 조건으로 허용, 유지 관리비는 연 매출 US$10,000 이상 영리 사용자만.
        'Json.More.Net'                    = 'MIT (binary: Open Source Maintenance Fee EULA)'
        'JsonPointer.Net'                  = 'MIT (binary: Open Source Maintenance Fee EULA)'
        'JsonSchema.Net'                   = 'MIT (binary: Open Source Maintenance Fee EULA)'
        # Ude.NetStandard(z440.atl.core 의존)는 nuspec license type="file"인 COPYING에 "See license directory"만 있다. Mozilla Universal Charset Detector 이식이라 원본과 같은 3중 라이선스.
        'Ude.NetStandard'                  = 'MPL-1.1 / GPL-2.0 / LGPL-2.1'
        # AvalonDock(BigDataBook)은 nuspec license type="file"이고 패키지의 LICENSE가 Ms-PL이다.
        'Dirkster.AvalonDock'              = 'MS-PL'
        'Dirkster.AvalonDock.Core'         = 'MS-PL'
        'Dirkster.AvalonDock.Serializer.Xml' = 'MS-PL'
        'Dirkster.AvalonDock.Themes.VS'    = 'MS-PL'
        'Dirkster.AvalonDock.Themes.VS2013' = 'MS-PL'
        # Clipper2(BigRoom)는 nuspec license type="file"이고 패키지의 License.txt가 Boost Software License 1.0이다.
        'Clipper2'                         = 'BSL-1.0'
        # HdrHistogram(BigLoad)은 nuspec이 licenseUrl(GitHub LICENSE.txt)이고 전문이 CC0 1.0과 BSD-2-Clause 중 선택이다.
        'HdrHistogram'                     = 'CC0-1.0 / BSD-2-Clause'
        # System.Security.Cryptography.ProtectedData(BigDump, ClrMD 의존)는 nuspec이 licenseUrl(corefx LICENSE.TXT)이고 패키지의 LICENSE.TXT가 MIT다.
        'System.Security.Cryptography.ProtectedData' = 'MIT'
        # OpenTK 4.3.0 하위 패키지는 nuspec에 라이선스가 없다 (같은 버전 OpenTK 메타패키지는 MIT).
        'OpenTK.Core'                      = 'MIT'
        'OpenTK.Compute'                   = 'MIT'
        'OpenTK.Graphics'                  = 'MIT'
        'OpenTK.Input'                     = 'MIT'
        'OpenTK.Mathematics'               = 'MIT'
        'OpenTK.OpenAL'                    = 'MIT'
        'OpenTK.Windowing.Common'          = 'MIT'
        'OpenTK.Windowing.Desktop'         = 'MIT'
        'OpenTK.Windowing.GraphicsLibraryFramework' = 'MIT'
    }

    $license    = $null
    $projectUrl = $null
    $nuspecPath = Join-Path $nugetPackageRootPath ("{0}\{1}\{0}.nuspec" -f $name.ToLower(), $version.ToLower())

    if(Test-Path $nuspecPath)
    {
        [xml]$nuspec  = [System.IO.File]::ReadAllText($nuspecPath)
        $metadata     = $nuspec.package.metadata

        if($metadata.license -and $metadata.license.type -eq 'expression')
        {
            $license = $metadata.license.'#text'
        }
        elseif($metadata.licenseUrl)
        {
            $license = $metadata.licenseUrl
        }

        $projectUrl = $metadata.projectUrl
    }

    if($overrideTable.ContainsKey($name))
    {
        $license = $overrideTable[$name]
    }

    if(-not $license)
    {
        $license = 'See package'
    }

    if(-not $projectUrl)
    {
        $projectUrl = "https://www.nuget.org/packages/$name"
    }

    return [ordered]@{ name = $name; license = $license; url = $projectUrl }
}

function Get-ThirdPartyList([string]$appDirectoryPath)
{
    $list = New-Object System.Collections.ArrayList

    [void]$list.Add([ordered]@{ name = '.NET Runtime / WPF'; license = 'MIT'; url = 'https://github.com/dotnet/runtime' })

    # NuGet이 아닌 네이티브 DLL로 들어간 구성 요소
    if(@('BigPlayer', 'BigSubtitle') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'mpv (libmpv)'; license = 'GPL-2.0-or-later'; url = 'https://github.com/mpv-player/mpv' })
        [void]$list.Add([ordered]@{ name = 'FFmpeg'; license = 'GPL-2.0-or-later'; url = 'https://ffmpeg.org' })
    }

    # BigRadio·BigAudio·BigWave·BigScribe·BigTTS는 FFmpeg LGPL 공유 빌드(--enable-version3) DLL을 exe에 내장했다가 %LOCALAPPDATA%\<앱>\FFMPEG에 풀어 쓴다.
    if(@('BigRadio', 'BigAudio', 'BigWave', 'BigScribe', 'BigTTS') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'FFmpeg n8.1.3 (avcodec, avformat, avutil, swresample; shared DLLs)'; license = 'LGPL-3.0-or-later'; url = 'https://ffmpeg.org' })
    }

    # BigVideoStream·BigVideo도 같은 빌드에 avdevice·avfilter·swscale을 더 넣었다 (%LOCALAPPDATA%\<앱>\FFMPEG).
    if(@('BigVideoStream', 'BigVideo') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'FFmpeg n8.1.3 (avcodec, avdevice, avfilter, avformat, avutil, swresample, swscale; shared DLLs)'; license = 'LGPL-3.0-or-later'; url = 'https://ffmpeg.org' })
    }

    # exe에 내장된 데이터 (출처 표기가 필요한 것 포함)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigWorldWatch')
    {
        [void]$list.Add([ordered]@{ name = 'IANA Time Zone Database 2026f'; license = 'Public domain'; url = 'https://www.iana.org/time-zones' })
        [void]$list.Add([ordered]@{ name = 'NodaTime tzdb2026f.nzd'; license = 'Apache-2.0'; url = 'https://nodatime.org/tzdb/' })
        [void]$list.Add([ordered]@{ name = 'timezone-boundary-builder 2026f, (c) OpenStreetMap contributors'; license = 'ODbL-1.0'; url = 'https://github.com/evansiroky/timezone-boundary-builder' })
        [void]$list.Add([ordered]@{ name = 'Natural Earth (1:50m land, 1:10m disputed areas)'; license = 'Public domain'; url = 'https://www.naturalearthdata.com/' })
        [void]$list.Add([ordered]@{ name = 'GeoNames (cities15000, alternateNamesV2, countryInfo)'; license = 'CC-BY-4.0'; url = 'https://www.geonames.org/' })
        [void]$list.Add([ordered]@{ name = 'Unicode CLDR 49'; license = 'Unicode-3.0'; url = 'https://cldr.unicode.org/' })
    }

    # BigClock : NodaTime 내장 tzdb와 BigWorldWatch에서 복사한 도시·국가·지도 데이터 (DATA-SOURCE.txt)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigClock')
    {
        [void]$list.Add([ordered]@{ name = 'IANA Time Zone Database 2026f'; license = 'Public domain'; url = 'https://www.iana.org/time-zones' })
        [void]$list.Add([ordered]@{ name = 'Natural Earth (1:50m land)'; license = 'Public domain'; url = 'https://www.naturalearthdata.com/' })
        [void]$list.Add([ordered]@{ name = 'GeoNames (cities15000, alternateNamesV2)'; license = 'CC-BY-4.0'; url = 'https://www.geonames.org/' })
        [void]$list.Add([ordered]@{ name = 'Unicode CLDR 49'; license = 'Unicode-3.0'; url = 'https://cldr.unicode.org/' })
    }

    # BigSchedule : NodaTime에 내장된 tzdb
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigSchedule')
    {
        [void]$list.Add([ordered]@{ name = 'IANA Time Zone Database 2026f'; license = 'Public domain'; url = 'https://www.iana.org/time-zones' })
    }

    # BigMetronome : 추 모형의 실측 자료와 녹음한 틱 소리
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigMetronome')
    {
        [void]$list.Add([ordered]@{ name = 'bmetr (Neewer NW-707 measurements, pendulum model, recorded tick)'; license = 'MIT'; url = 'https://github.com/Enchufa2/bmetr' })
    }

    # BigContourMap : SQLitePCLRaw가 싣는 네이티브 SQLite와 미리 정의한 색상표 값 (ColorRampPresetHelper)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigContourMap')
    {
        [void]$list.Add([ordered]@{ name = 'SQLite (e_sqlite3)'; license = 'Public domain'; url = 'https://sqlite.org/copyright.html' })
        [void]$list.Add([ordered]@{ name = 'matplotlib colormap terrain'; license = 'matplotlib License (PSF-based)'; url = 'https://matplotlib.org/stable/project/license.html' })
        [void]$list.Add([ordered]@{ name = 'matplotlib colormaps viridis, cividis'; license = 'CC0-1.0'; url = 'https://matplotlib.org/' })
        [void]$list.Add([ordered]@{ name = 'ColorBrewer 2.0 (YlGn, YlOrBr, Greys, BrBG, RdYlBu)'; license = 'Apache-2.0'; url = 'https://colorbrewer2.org/' })
    }

    # BigWave : 스펙트로그램 색상표 값 (viridis·inferno)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigWave')
    {
        [void]$list.Add([ordered]@{ name = 'matplotlib colormaps viridis, inferno'; license = 'CC0-1.0'; url = 'https://matplotlib.org/' })
    }

    # BigFont : 한글 집합·블록·글자 이름을 만드는 UCD 17.0 원문과 CP949 대응표 (전문은 zip의 LICENSES\UNICODE-LICENSE.txt)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigFont')
    {
        [void]$list.Add([ordered]@{ name = 'Unicode Character Database 17.0.0 (UnicodeData.txt, Blocks.txt, Jamo.txt), Copyright (c) 1991-2026 Unicode, Inc.'; license = 'Unicode-3.0'; url = 'https://www.unicode.org/Public/17.0.0/ucd/' })
        [void]$list.Add([ordered]@{ name = 'cp949 to Unicode table 2.01 (CP949.TXT, Microsoft; unicode.org MAPPINGS)'; license = 'Unicode-3.0'; url = 'https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/WINDOWS/CP949.TXT' })
    }

    # BigCalendar·BigLH·BigClipboard·BigSQLite·BigClaudeDesktop·BigERD·BigOrca·BigTimeTrack·BigChartGallery·BigAtrium : SQLitePCLRaw가 싣는 네이티브 SQLite
    if(@('BigCalendar', 'BigLH', 'BigClipboard', 'BigSQLite', 'BigClaudeDesktop', 'BigERD', 'BigOrca', 'BigTimeTrack', 'BigChartGallery', 'BigAtrium') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'SQLite (e_sqlite3)'; license = 'Public domain'; url = 'https://sqlite.org/copyright.html' })
    }

    # BigMermaid : mermaid 12.3.0의 문법(렉서 규칙)·배치·도형·테마 값·샘플을 C#으로 옮긴 부분
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigMermaid')
    {
        [void]$list.Add([ordered]@{ name = 'mermaid 12.3.0 (grammar, layout and shape code, theme values, samples), Copyright (c) 2014 - 2022 Knut Sveidqvist'; license = 'MIT'; url = 'https://github.com/mermaid-js/mermaid' })
    }

    # BigMarkdown·BigOrca : mermaid 블록을 BigMermaidLibrary(BigMermaid 폴더, ProjectReference)로 그린다
    if(@('BigMarkdown', 'BigOrca') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'mermaid 12.3.0 (grammar, layout and shape code, theme values; via BigMermaidLibrary), Copyright (c) 2014 - 2022 Knut Sveidqvist'; license = 'MIT'; url = 'https://github.com/mermaid-js/mermaid' })
    }

    # BigOrca : Orca의 설계·동작을 참고해 다시 구현했고, 이모지 짧은 이름 표를 내장한다 (전문은 zip의 LICENSES\BigOrca-THIRD-PARTY-LICENSES.txt)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigOrca')
    {
        [void]$list.Add([ordered]@{ name = 'Orca 1.4.214 (design and behavior reference), Copyright (c) 2026 Lovecast Inc.'; license = 'MIT'; url = 'https://github.com/stablyai/orca' })
        [void]$list.Add([ordered]@{ name = 'emojibase-data (English shortcodes), Copyright (c) 2017-2019 Miles Johnson'; license = 'MIT'; url = 'https://github.com/milesj/emojibase' })
    }

    # BigAtrium : Atrium을 다시 구현하고 SQL 마이그레이션을 그대로 쓴다 (전문은 zip의 LICENSES\BigAtrium-THIRD-PARTY-LICENSES.txt)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigAtrium')
    {
        [void]$list.Add([ordered]@{ name = 'Atrium (design, wire contract and SQL migrations), Copyright (c) 2026 Gary Basin'; license = 'AGPL-3.0-or-later'; url = $null })
        [void]$list.Add([ordered]@{ name = 'whisper.cpp / ggml (in Whisper.net.Runtime), Copyright (c) 2023-2026 The ggml authors'; license = 'MIT'; url = 'https://github.com/ggml-org/whisper.cpp' })
        [void]$list.Add([ordered]@{ name = 'NanumGothicCoding'; license = 'SIL OFL 1.1'; url = $null })
    }

    # BigClassDiagram : BigMermaid의 classDiagram 파서·배치·렌더러를 복사 (mermaid 12.3.0, 배치 구조는 dagre-d3-es 7.0.14를 따름)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigClassDiagram')
    {
        [void]$list.Add([ordered]@{ name = 'mermaid 12.3.0 (class diagram grammar, layout and shape code, theme values), Copyright (c) 2014 - 2022 Knut Sveidqvist'; license = 'MIT'; url = 'https://github.com/mermaid-js/mermaid' })
        [void]$list.Add([ordered]@{ name = 'dagre-d3-es 7.0.14 (layered layout structure), Copyright (c) 2013 Chris Pettitt'; license = 'MIT'; url = 'https://github.com/tbo47/dagre-es' })
    }

    # BigSequenceDiagram : BigMermaid의 sequenceDiagram 파서·배치·렌더러와 테마 값을 가져옴 (mermaid 12.3.0)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigSequenceDiagram')
    {
        [void]$list.Add([ordered]@{ name = 'mermaid 12.3.0 (sequence diagram grammar, layout and shape code, theme values), Copyright (c) 2014 - 2022 Knut Sveidqvist'; license = 'MIT'; url = 'https://github.com/mermaid-js/mermaid' })
    }

    # BigOCR : exe에 내장한 PaddleOCR 모델(ONNX로 변환)과 OpenCvSharp4.runtime.win 네이티브 DLL에 들어 있는 OpenCV·FFmpeg
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigOCR')
    {
        [void]$list.Add([ordered]@{ name = 'PaddleOCR / PaddleX models (PP-OCRv5_server_det, korean_PP-OCRv5_mobile_rec and dictionary, PP-LCNet_x1_0_textline_ori, PP-LCNet_x1_0_doc_ori, UVDoc; converted to ONNX), Copyright (c) PaddlePaddle Authors'; license = 'Apache-2.0'; url = 'https://github.com/PaddlePaddle/PaddleOCR' })
        [void]$list.Add([ordered]@{ name = 'OpenCV 4.10.0 (in OpenCvSharpExtern.dll)'; license = 'Apache-2.0'; url = 'https://opencv.org' })
        [void]$list.Add([ordered]@{ name = 'FFmpeg (opencv_videoio_ffmpeg4100_64.dll, OpenCV build; shared DLL)'; license = 'LGPL-2.1-or-later'; url = 'https://ffmpeg.org' })
    }

    # BigScraping : 인코딩 레이블 표를 WHATWG Encoding 표준의 encodings.json에서 그대로 옮김
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigScraping')
    {
        [void]$list.Add([ordered]@{ name = 'WHATWG Encoding Standard (encoding label table, encodings.json), Copyright (c) WHATWG (Apple, Google, Mozilla, Microsoft)'; license = 'CC-BY-4.0'; url = 'https://encoding.spec.whatwg.org/' })
    }

    # BigDuplicate : pHash/dHash를 imagehash 4.3.2 정의로 구하고, 회색조(Convert.c L24)·LANCZOS 크기 조정(Resample.c)은 Pillow 코드를 C#으로 옮김
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigDuplicate')
    {
        [void]$list.Add([ordered]@{ name = 'Pillow (grayscale conversion and LANCZOS resampling code), Copyright (c) 1997-2011 Secret Labs AB, (c) 1995-2011 Fredrik Lundh and contributors, (c) 2010 Jeffrey ''Alex'' Clark and contributors'; license = 'MIT-CMU'; url = 'https://github.com/python-pillow/Pillow' })
        [void]$list.Add([ordered]@{ name = 'ImageHash 4.3.2 (pHash/dHash definitions), Copyright (c) 2013-2022 Johannes Buchner'; license = 'BSD-2-Clause'; url = 'https://github.com/JohannesBuchner/imagehash' })
    }

    # BigPE : imphash용 서수 이름 표를 pefile 2024.8.26의 ordlookup에서 옮김 (전문은 zip의 LICENSES\OrdinalLookupHelper-LICENSE.txt)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigPE')
    {
        [void]$list.Add([ordered]@{ name = 'pefile 2024.8.26 (ordlookup ordinal name tables), Copyright (c) 2004-2024 Ero Carrera'; license = 'MIT'; url = 'https://github.com/erocarrera/pefile' })
    }

    # BigWeather : 기상청 단기예보 조회서비스 활용가이드의 격자 위경도 표(kma-grid-2610.csv)를 exe에 내장 (공공누리 제1유형, 출처표시)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigWeather')
    {
        [void]$list.Add([ordered]@{ name = '기상청 단기예보 조회서비스 활용가이드 격자 위경도 표 / KMA short-term forecast service grid coordinate table (data.go.kr 15084084), 기상청 (Korea Meteorological Administration)'; license = 'KOGL Type 1 (공공누리 제1유형, 출처표시)'; url = 'https://www.data.go.kr/data/15084084/openapi.do' })
    }

    # BigApartment : 행정표준코드관리시스템 법정동코드 전체 자료(2026-11-25 판)를 LegalDongCode.zip으로 exe에 내장
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigApartment')
    {
        [void]$list.Add([ordered]@{ name = '행정표준코드관리시스템 법정동코드 (2026-11-25) / Legal-dong codes from the Administrative Standard Code Management System, 행정안전부 (Ministry of the Interior and Safety)'; license = 'Public data (공공데이터)'; url = 'https://www.code.go.kr/' })
    }

    # BigLAN : 제조사 표(oui.txt.gz)를 Wireshark manuf(IEEE 등록 목록에서 생성, 라이선스 표기 없음)의 MAC 블록·정식 이름 열로 만들어 exe에 내장
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigLAN')
    {
        [void]$list.Add([ordered]@{ name = 'IEEE Registration Authority MAC address block assignments (MA-L, MA-M, MA-S), via Wireshark manuf (2026-12-09 snapshot)'; license = 'Public registry listing (no license stated)'; url = 'https://www.wireshark.org/download/automated/data/manuf' })
    }

    # BigBLE : 서비스·특성·회사 이름과 값 형식 표(BluetoothData.txt.gz)를 Bluetooth SIG 공개 저장소의 YAML에서 사실 정보만 옮겨 exe에 내장 (저장소에 라이선스 표기 없음)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigBLE')
    {
        [void]$list.Add([ordered]@{ name = 'Bluetooth SIG Assigned Numbers and GATT value formats (names, numbers and field layouts, 2026-12-18 snapshot)'; license = 'Public specification data (no license granted; facts only)'; url = 'https://bitbucket.org/bluetooth-SIG/public' })
    }

    # BigVirtualFile : exFAT 명세 7.2.5.1절의 권장 대문자 표(UpcaseTable.bin)를 exe에 내장
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigVirtualFile')
    {
        [void]$list.Add([ordered]@{ name = 'Recommended Up-case Table from the Microsoft exFAT file system specification'; license = 'Public specification data (facts only)'; url = 'https://learn.microsoft.com/windows/win32/fileio/exfat-specification' })
    }

    # BigTrain : 산 지형(Terrain.bin)을 swisstopo swissALTI3D 고도 자료로 만들어 exe에 내장 (출처 표시 조건)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigTrain')
    {
        [void]$list.Add([ordered]@{ name = 'swissALTI3D terrain data (derived height grid), Source: Federal Office of Topography swisstopo'; license = 'swisstopo Open Government Data terms (free use, source must be acknowledged)'; url = 'https://www.swisstopo.admin.ch/en/terms-of-use-free-geodata-and-geoservices' })
    }

    # BigRailway : 내장 노선 데이터 (railway-data.json은 OSM 파생 데이터베이스라 zip의 DATA 폴더에 ODbL로 함께 넣는다)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigRailway')
    {
        [void]$list.Add([ordered]@{ name = 'OpenStreetMap data (station coordinates, English names, line colors), (c) OpenStreetMap contributors'; license = 'ODbL-1.0'; url = 'https://www.openstreetmap.org/copyright' })
        [void]$list.Add([ordered]@{ name = 'BigRailway railway-data.json (DATA folder; derived database of the data in this list)'; license = 'ODbL-1.0'; url = $null })
        [void]$list.Add([ordered]@{ name = '국토교통부 도시철도 노선별 경유역 정보 / MOLIT urban railway route station data (data.go.kr 15142034)'; license = 'data.go.kr, no usage restriction (이용허락범위 제한 없음)'; url = 'https://www.data.go.kr/data/15142034/openapi.do' })
        [void]$list.Add([ordered]@{ name = '서울교통공사·부산교통공사·광주교통공사 역간 소요시간 / station-to-station times published by Seoul Metro, Busan Transportation Corp., Gwangju Metropolitan Rapid Transit Corp.'; license = 'Public data (data.go.kr)'; url = 'https://www.data.go.kr/' })
    }

    # BigGlobe·BigSky : exe에 내장한 지도·도시 자료 (BigGlobeLibrary의 GlobeData.bin)
    if(@('BigGlobe', 'BigSky') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'Natural Earth 5.1.2 (1:10m, Korean point-of-view edition; country boundaries, populated places)'; license = 'Public domain'; url = 'https://www.naturalearthdata.com/' })
        [void]$list.Add([ordered]@{ name = 'GeoNames (city coordinates, population, time zones; some names and coordinates were corrected)'; license = 'CC-BY-4.0'; url = 'https://www.geonames.org/' })
        [void]$list.Add([ordered]@{ name = 'Unicode CLDR 48 (country names)'; license = 'Unicode-3.0'; url = 'https://cldr.unicode.org/' })
        [void]$list.Add([ordered]@{ name = 'Wikidata (city name and coordinate checks)'; license = 'CC0-1.0'; url = 'https://www.wikidata.org/' })
    }

    # BigSky·BigRoom : exe에 내장한 천문·시간대 자료와 ERFA 이식 코드 (BigRoom은 BigSkyLibrary를 참조한다. Stellarium·OSM 파생 자료 파일은 zip의 DATA 폴더에도 넣는다)
    if(@('BigSky', 'BigRoom') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'JPL DE440s planetary ephemeris, courtesy NASA/JPL-Caltech'; license = 'Public data (NASA/JPL)'; url = 'https://ssd.jpl.nasa.gov/planets/eph_export.html' })
        [void]$list.Add([ordered]@{ name = 'Hipparcos Catalogue (ESA 1997) and Hipparcos, the New Reduction (van Leeuwen 2007)'; license = 'Public scientific data (source acknowledged)'; url = 'https://cdsarc.cds.unistra.fr/viz-bin/cat/I/311' })
        [void]$list.Add([ordered]@{ name = 'Constellation boundaries, Roman 1987 (CDS VI/49)'; license = 'Public scientific data (source acknowledged)'; url = 'https://cdsarc.cds.unistra.fr/viz-bin/cat/VI/49' })
        [void]$list.Add([ordered]@{ name = 'Stellarium modern sky culture (constellation lines, star names; converted into Constellation.bin and Star.bin in the DATA folder), (c) Stellarium contributors'; license = 'CC-BY-SA-4.0'; url = 'https://github.com/Stellarium/stellarium' })
        [void]$list.Add([ordered]@{ name = 'IERS Earth orientation parameters and leap seconds'; license = 'Public scientific data (source acknowledged)'; url = 'https://www.iers.org' })
        [void]$list.Add([ordered]@{ name = 'IANA Time Zone Database 2026f'; license = 'Public domain'; url = 'https://www.iana.org/time-zones' })
        [void]$list.Add([ordered]@{ name = 'timezone-boundary-builder 2026f (converted into TimeZoneBoundary.bin in the DATA folder), (c) OpenStreetMap contributors'; license = 'ODbL-1.0'; url = 'https://github.com/evansiroky/timezone-boundary-builder' })
        # 전문은 BigSkyLibrary의 ERFA-LICENSE.txt가 LICENSES에 들어간다.
        [void]$list.Add([ordered]@{ name = 'ERFA'; license = 'BSD-3-Clause'; url = 'https://github.com/liberfa/erfa' })
    }

    # BigImageEdit·BigExplorer·BigGlobe·BigSky·BigRoom·BigChartGallery·BigDownloadWebImage·BigPhotoBook : SkiaSharp 네이티브 라이브러리(libSkiaSharp.dll)에 들어 있는 Skia와 코덱
    if(@('BigImageEdit', 'BigExplorer', 'BigGlobe', 'BigSky', 'BigRoom', 'BigChartGallery', 'BigDownloadWebImage', 'BigAtrium', 'BigPhotoBook') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'Skia (in libSkiaSharp)'; license = 'BSD-3-Clause'; url = 'https://skia.org' })
        [void]$list.Add([ordered]@{ name = 'libwebp (in libSkiaSharp)'; license = 'BSD-3-Clause'; url = 'https://chromium.googlesource.com/webm/libwebp' })
        [void]$list.Add([ordered]@{ name = 'libjpeg-turbo (in libSkiaSharp)'; license = 'IJG, BSD-3-Clause'; url = 'https://libjpeg-turbo.org' })
        [void]$list.Add([ordered]@{ name = 'libpng (in libSkiaSharp)'; license = 'libpng-2.0'; url = 'http://www.libpng.org/pub/png/libpng.html' })
        [void]$list.Add([ordered]@{ name = 'zlib (in libSkiaSharp)'; license = 'Zlib'; url = 'https://zlib.net' })
    }

    # BigPDF·BigOrca·BigAtrium : bblanchon.PDFium.Win32 패키지의 pdfium.dll에 들어 있는 PDFium과 그 구성 요소 (전문은 zip의 LICENSES\BigPDF-THIRD-PARTY-LICENSES.txt 또는 PDFium-THIRD-PARTY-LICENSES.txt)
    if(@('BigPDF', 'BigOrca', 'BigAtrium') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'PDFium chromium/8179 (in pdfium.dll), Copyright 2014 The PDFium Authors'; license = 'BSD-3-Clause, Apache-2.0'; url = 'https://pdfium.googlesource.com/pdfium/' })
        [void]$list.Add([ordered]@{ name = 'Abseil (in pdfium.dll)'; license = 'Apache-2.0'; url = 'https://abseil.io' })
        [void]$list.Add([ordered]@{ name = 'Anti-Grain Geometry 2.3 (in pdfium.dll), Copyright (C) 2002-2005 Maxim Shemanarev'; license = 'AGG License'; url = $null })
        [void]$list.Add([ordered]@{ name = 'Dragonbox (in pdfium.dll)'; license = 'Apache-2.0 WITH LLVM-exception OR BSL-1.0'; url = 'https://github.com/jk-jeon/dragonbox' })
        [void]$list.Add([ordered]@{ name = 'fast_float (in pdfium.dll)'; license = 'MIT'; url = 'https://github.com/fastfloat/fast_float' })
        [void]$list.Add([ordered]@{ name = 'FreeType (in pdfium.dll). Portions of this software are copyright (c) The FreeType Project (www.freetype.org). All rights reserved.'; license = 'FTL'; url = 'https://freetype.org' })
        [void]$list.Add([ordered]@{ name = 'HarfBuzz (in pdfium.dll)'; license = 'Old MIT'; url = 'https://harfbuzz.github.io' })
        [void]$list.Add([ordered]@{ name = 'Highway (in pdfium.dll)'; license = 'Apache-2.0'; url = 'https://github.com/google/highway' })
        [void]$list.Add([ordered]@{ name = 'ICU (in pdfium.dll)'; license = 'Unicode-3.0'; url = 'https://icu.unicode.org' })
        [void]$list.Add([ordered]@{ name = 'Little CMS (in pdfium.dll)'; license = 'MIT'; url = 'https://www.littlecms.com' })
        [void]$list.Add([ordered]@{ name = 'libjpeg-turbo (in pdfium.dll). This software is based in part on the work of the Independent JPEG Group.'; license = 'IJG, BSD-3-Clause, Zlib'; url = 'https://libjpeg-turbo.org' })
        [void]$list.Add([ordered]@{ name = 'OpenJPEG (in pdfium.dll)'; license = 'BSD-2-Clause'; url = 'https://www.openjpeg.org' })
        [void]$list.Add([ordered]@{ name = 'libpng (in pdfium.dll)'; license = 'libpng-2.0'; url = 'http://www.libpng.org/pub/png/libpng.html' })
        [void]$list.Add([ordered]@{ name = 'LLVM libc (in pdfium.dll)'; license = 'Apache-2.0 WITH LLVM-exception'; url = 'https://libc.llvm.org' })
        [void]$list.Add([ordered]@{ name = 'simdutf (in pdfium.dll)'; license = 'MIT'; url = 'https://github.com/simdutf/simdutf' })
        [void]$list.Add([ordered]@{ name = 'zlib (in pdfium.dll)'; license = 'Zlib'; url = 'https://zlib.net' })
    }

    # BigRegex : exe에 내장했다가 %LOCALAPPDATA%\BigRegex\PYTHON에 풀어 쓰는 python.org embeddable 최소 구성 (전문은 zip의 LICENSES\BigRegex-Python-LICENSE.txt)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigRegex')
    {
        [void]$list.Add([ordered]@{ name = 'Python 3.14.7 Windows embeddable package (python.exe, python314.dll, standard library, unicodedata), Copyright (c) 2001 Python Software Foundation'; license = 'PSF-2.0'; url = 'https://www.python.org' })
        [void]$list.Add([ordered]@{ name = 'Microsoft Visual C++ Runtime (vcruntime140.dll, vcruntime140_1.dll; shipped with the Python embeddable package)'; license = 'Microsoft Distributable Code'; url = $null })
    }

    # BigQR·BigOTP : ZXingCpp 패키지의 네이티브 ZXing.dll(zxing-cpp 3.2.0)에 들어 있는 libzueci (전문은 zip의 LICENSES\BigQR-THIRD-PARTY-LICENSES.txt 또는 ZXingCpp-THIRD-PARTY-LICENSES.txt)
    if(@('BigQR', 'BigOTP') -contains (Split-Path -Leaf $appDirectoryPath))
    {
        [void]$list.Add([ordered]@{ name = 'zxing-cpp 3.2.0 (native core, ZXing.dll), Copyright 2016 ZXing authors, 2016 Nu-book Inc., 2017-2026 Axel Waggershauser'; license = 'Apache-2.0'; url = 'https://github.com/zxing-cpp/zxing-cpp' })
        [void]$list.Add([ordered]@{ name = 'libzueci 1.0.1 (in ZXing.dll), Copyright (C) 2022 gitlost'; license = 'BSD-3-Clause'; url = 'https://github.com/gitlost/libzueci' })
    }

    # BigBarCode : ZXingCpp 0.5.7의 ZXing.dll(zxing-cpp 3.2.3)에 들어 있는 libzueci·libzint와 내장한 GS1 구문 사전 (전문은 zip의 LICENSES 폴더에 넣는 앱 내장 고지)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigBarCode')
    {
        [void]$list.Add([ordered]@{ name = 'zxing-cpp 3.2.3 (native core, ZXing.dll), Copyright 2016 ZXing authors, 2016 Nu-book Inc., 2017-2026 Axel Waggershauser'; license = 'Apache-2.0'; url = 'https://github.com/zxing-cpp/zxing-cpp' })
        [void]$list.Add([ordered]@{ name = 'libzueci 1.0.1 (in ZXing.dll), Copyright (C) 2022 gitlost'; license = 'BSD-3-Clause'; url = 'https://github.com/gitlost/libzueci' })
        [void]$list.Add([ordered]@{ name = 'libzint (in ZXing.dll), Copyright (C) 2008-2026 Robin Stuart and the Zint contributors'; license = 'BSD-3-Clause'; url = 'https://github.com/zint/zint' })
        [void]$list.Add([ordered]@{ name = 'GS1 Barcode Syntax Dictionary (commit 941f2a3e), Copyright (c) 2020-2021 BWIPP project, 2020-2021 Zint Project, 2021-2026 GS1 AISBL'; license = 'Apache-2.0'; url = 'https://github.com/gs1/gs1-syntax-dictionary' })
    }

    # BigOTP : 단어 조합 비밀번호용 EFF Large Wordlist(7,776단어)를 exe에 내장
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigOTP')
    {
        [void]$list.Add([ordered]@{ name = 'EFF Large Wordlist for passphrases (eff_large_wordlist.txt), Electronic Frontier Foundation'; license = 'CC-BY-3.0-US'; url = 'https://www.eff.org/dice' })
    }

    # BigScribe : whisper.cpp 런타임(cpu·vulkan·cuda)마다 함께 풀어 쓰는 VC++ 런타임 (whisper.cpp·Silero VAD·Whisper 가중치는 LICENSE 폴더 파일로 들어감)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigScribe')
    {
        [void]$list.Add([ordered]@{ name = 'Microsoft Visual C++ Runtime (msvcp140.dll, vcomp140.dll, vcruntime140.dll, vcruntime140_1.dll)'; license = 'Microsoft Distributable Code'; url = $null })
    }

    # BigImageConvert : NetVips.Native.win-x64 8.18.8의 libvips-42.dll에 정적으로 들어 있는 구성 요소 (THIRD-PARTY-NOTICES.md·versions.json, 전문은 zip의 LICENSES)
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigImageConvert')
    {
        foreach($item in @(
            @('libvips 8.18.8', 'LGPL-3.0-or-later', 'https://www.libvips.org'),
            @('aom 3.15.3', 'BSD-2-Clause, AOM Patent License 1.0', 'https://aomedia.org'),
            @('cairo 1.18.6', 'MPL-1.1', 'https://www.cairographics.org'),
            @('cgif 0.5.4', 'MIT', 'https://github.com/dloebl/cgif'),
            @('expat 2.11.0', 'MIT', 'https://libexpat.github.io'),
            @('fontconfig 2.18.4', 'fontconfig License', 'https://www.freedesktop.org/wiki/Software/fontconfig/'),
            @('FreeType 2.15.0', 'FTL', 'https://freetype.org'),
            @('fribidi 1.0.18', 'LGPL-3.0', 'https://github.com/fribidi/fribidi'),
            @('GLib 2.91.0', 'LGPL-3.0', 'https://gitlab.gnome.org/GNOME/glib'),
            @('HarfBuzz 15.2.0', 'MIT', 'https://harfbuzz.github.io'),
            @('Highway 1.4.0', 'BSD-3-Clause', 'https://github.com/google/highway'),
            @('Little CMS 2.20', 'MIT', 'https://www.littlecms.com'),
            @('libarchive 3.8.11', 'BSD-2-Clause', 'https://www.libarchive.org'),
            @('libexif 0.6.26', 'LGPL-3.0', 'https://libexif.github.io'),
            @('libffi 3.8.2', 'MIT', 'https://sourceware.org/libffi/'),
            @('libheif 1.23.7', 'LGPL-3.0', 'https://github.com/strukturag/libheif'),
            @('libimagequant 2.4.1', 'BSD-2-Clause', 'https://github.com/lovell/libimagequant'),
            @('libnsgif', 'MIT', 'https://www.netsurf-browser.org/projects/libnsgif/'),
            @('libpng 1.6.59', 'libpng-2.0', 'http://www.libpng.org/pub/png/libpng.html'),
            @('librsvg 2.63.4', 'LGPL-3.0', 'https://gitlab.gnome.org/GNOME/librsvg'),
            @('libtiff 4.7.2', 'libtiff License', 'https://libtiff.gitlab.io/libtiff/'),
            @('libultrahdr 2.0.2', 'MIT', 'https://github.com/google/libultrahdr'),
            @('libwebp 1.6.0', 'BSD-3-Clause', 'https://chromium.googlesource.com/webm/libwebp'),
            @('libxml2 2.15.4', 'MIT', 'https://gitlab.gnome.org/GNOME/libxml2'),
            @('Pango 1.58.2', 'LGPL-3.0', 'https://gitlab.gnome.org/GNOME/pango'),
            @('pixman 0.46.4', 'MIT', 'https://www.pixman.org'),
            @('proxy-libintl 0.5', 'LGPL-3.0', 'https://github.com/frida/proxy-libintl'),
            @('zlib-ng 2.3.3', 'Zlib', 'https://github.com/zlib-ng/zlib-ng')))
        {
            [void]$list.Add([ordered]@{ name = $item[0] + ' (in libvips-42.dll)'; license = $item[1]; url = $item[2] })
        }

        [void]$list.Add([ordered]@{ name = 'mozjpeg 0826579 (in libvips-42.dll). This software is based in part on the work of the Independent JPEG Group.'; license = 'Zlib, IJG, BSD-3-Clause'; url = 'https://github.com/mozilla/mozjpeg' })
    }

    $packageTable = [ordered]@{}

    # 테스트·검증 프로젝트(VERIFICATION, verify)와 조사 자료(RESEARCH, 내려받은 원본 소스)의 패키지는 배포본에 들어가지 않는다.
    $projectFileList = Get-ChildItem $appDirectoryPath -Recurse -Filter *.csproj |
        Where-Object { $_.FullName -notmatch '\\(bin|obj|publish|RESEARCH|VERIFICATION|verify)\\' } |
        Where-Object { $_.Name -notmatch 'Tests?\.csproj$' }

    foreach($projectFile in $projectFileList)
    {
        $assetsPath = Join-Path $projectFile.DirectoryName 'obj\project.assets.json'

        if(Test-Path $assetsPath)
        {
            $assets = [System.IO.File]::ReadAllText($assetsPath) | ConvertFrom-Json

            foreach($property in $assets.libraries.PSObject.Properties)
            {
                if($property.Value.type -ne 'package') { continue }

                $parts = $property.Name.Split('/')

                $packageTable[$parts[0]] = $parts[1]
            }
        }
        else
        {
            $text = [System.IO.File]::ReadAllText($projectFile.FullName)

            foreach($match in [regex]::Matches($text, '<PackageReference\s+Include="([^"]+)"\s+Version="([^"]+)"'))
            {
                $packageTable[$match.Groups[1].Value] = $match.Groups[2].Value
            }
        }
    }

    foreach($name in ($packageTable.Keys | Sort-Object))
    {
        # 빌드 전용 패키지와 다른 플랫폼용 런타임 패키지는 배포본에 들어가지 않는다.
        if($name -eq 'Microsoft.NET.ILLink.Tasks') { continue }
        if(@('NETStandard.Library', 'Microsoft.NETCore.Platforms') -contains $name) { continue }
        if($name -match '\.(android|linux|osx|macOS|ios|maccatalyst|win-arm64|win-x86)(-|$|\.)') { continue }
        if($name -match '\.runtime\.(android|linux|osx|win-arm64|win-x86)') { continue }

        [void]$list.Add((Get-PackageLicense $name $packageTable[$name]))
    }

    foreach($licenseFile in (Get-LicenseFileList $appDirectoryPath))
    {
        # FFMPEG\LICENSE.txt는 위에서 넣은 FFmpeg 항목의 전문이다.
        if($licenseFile.Directory.Name -eq 'FFMPEG') { continue }

        # BigPE의 OrdinalLookupHelper-LICENSE.txt는 위에서 넣은 pefile 항목의 전문이다.
        if($licenseFile.Name -eq 'OrdinalLookupHelper-LICENSE.txt') { continue }

        $text = [System.IO.File]::ReadAllText($licenseFile.FullName)

        $license = 'See file'

        if($text -match 'SIL OPEN FONT LICENSE')  { $license = 'SIL OFL 1.1' }
        elseif($text -match 'GUST Font License')  { $license = 'GUST Font License' }
        elseif($text -match 'Apache License')     { $license = 'Apache-2.0' }
        elseif($text -match 'MIT License')        { $license = 'MIT' }
        elseif($text -match 'UNICODE LICENSE V3') { $license = 'Unicode-3.0' }

        $name = $licenseFile.BaseName -replace '(-GUST-FONT-LICENSE|-OFL|-LICENSE)$', ''

        if($name -eq 'OFL') { $name = 'NanumGothicCoding' }
        if($name -eq 'FREERDP') { $name = 'FreeRDP' }

        if(-not ($list | Where-Object { $_.name -eq $name }))
        {
            [void]$list.Add([ordered]@{ name = $name; license = $license; url = $null })
        }
    }

    return ,$list
}

function Get-LicenseFileList([string]$appDirectoryPath)
{
    $searchPathList = @($appDirectoryPath)

    # BigMarkdown은 다른 폴더의 BigMermaidLibrary(나눔고딕코딩 글꼴 포함)를 참조한다.
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigMarkdown')
    {
        $searchPathList += Join-Path (Split-Path -Parent $appDirectoryPath) 'BigMermaid\BigMermaidLibrary'
    }

    # BigRoom은 다른 폴더의 BigSkyLibrary(ERFA 이식 코드)를 참조한다.
    if((Split-Path -Leaf $appDirectoryPath) -eq 'BigRoom')
    {
        $searchPathList += Join-Path (Split-Path -Parent $appDirectoryPath) 'BigSky\BigSkyLibrary'
    }

    # 검증용 파이썬 가상 환경(.venv, venv)의 패키지와 조사 자료(RESEARCH), 검증 자료(verify)는 배포본에 들어가지 않는다.
    return Get-ChildItem $searchPathList -Recurse -File -Include '*LICENSE*.txt', '*OFL*.txt' |
        Where-Object { $_.FullName -notmatch '\\(bin|obj|publish|\.?venv|RESEARCH|verify)\\' } |
        Sort-Object Name -Unique
}

function Get-ReadmeText([string]$name, [string]$version, [string[]]$exeNameList)
{
    $runTextKo = "$name.exe를 두 번 클릭하면 실행됩니다."
    $runTextEn = "Double-click $name.exe to start."

    if($exeNameList.Count -gt 1)
    {
        $runTextKo = (($exeNameList | ForEach-Object { "$_.exe" }) -join ' 또는 ') + '를 두 번 클릭하면 실행됩니다.'
        $runTextEn = 'Double-click ' + (($exeNameList | ForEach-Object { "$_.exe" }) -join ' or ') + ' to start.'
    }

    # BigOrca는 클라이언트만 직접 실행하고 나머지 exe는 클라이언트·서버가 띄운다.
    if($name -eq 'BigOrca')
    {
        $runTextKo = 'BigOrcaClient.exe를 두 번 클릭하면 실행됩니다. exe 4개는 같은 폴더에 두세요.'
        $runTextEn = 'Double-click BigOrcaClient.exe to start. Keep the four exe files in the same folder.'
    }

    # BigAtrium은 서버·클라이언트·런타임을 쓰는 곳에서 각각 실행하고, 서버에는 따로 준비할 것이 있다.
    if($name -eq 'BigAtrium')
    {
        $runTextKo = "서버 PC에서는 BigAtriumServer.exe,`n쓰는 사람마다 BigAtriumClient.exe를 두 번 클릭하면 실행됩니다. AI 에이전트를 쓰려면 서버 PC에서`nBigAtriumRuntime.exe도 실행합니다. 서버에는 PostgreSQL과 MinIO(S3 호환 저장소)가 따로 필요합니다."
        $runTextEn = "On the server PC, double-click BigAtriumServer.exe;`non each user's PC, double-click BigAtriumClient.exe. To use AI agents, also run`nBigAtriumRuntime.exe on the server PC. The server needs PostgreSQL and MinIO (S3-compatible storage)."
    }

    # BigChat은 서버 PC와 사용자 PC에서 실행할 exe가 다르고, 서버에는 따로 준비할 것이 있다.
    if($name -eq 'BigChat')
    {
        $runTextKo = "서버 PC에서는 BigChatServer.exe,`n사용자 PC에서는 BigChatClient.exe를 두 번 클릭하면 실행됩니다. 서버에는 PostgreSQL, Redis,`nMinIO(S3 호환 저장소)가 따로 필요합니다. 설정 방법은 아래 소개 페이지에 있습니다."
        $runTextEn = "On the server PC, double-click BigChatServer.exe;`non each user's PC, double-click BigChatClient.exe. The server also needs PostgreSQL, Redis`nand MinIO (S3-compatible storage). See the page below for setup."
    }

    if($agplAppList -contains $name)
    {
        return @"
$name $version
==============================

[한국어]

설치 없이 바로 쓰는 무료 프로그램입니다. $runTextKo
Windows 10/11 64비트에서 돌아가며 .NET을 따로 설치할 필요가 없습니다.
처음 설정하는 방법은 INSTALL.txt에 있습니다.

소개와 새 버전: $siteUrl/apps/$name/
도움말: $siteUrl/help/

라이선스: AGPL-3.0-or-later
이 프로그램은 Atrium(Copyright (C) 2026 Gary Basin, AGPL-3.0-or-later)을 .NET으로 다시 구현한
것이라, 프로그램 전체가 GNU Affero General Public License 3.0 이상 조건으로 배포됩니다.
AGPL 조건에 따라 복사·수정·재배포할 수 있습니다. AGPL 전문은 LICENSES 폴더에 있습니다.
어떤 보증도 없이 '있는 그대로' 제공되며, 사용하면서 생긴 손해에 대해 제작자는
책임지지 않습니다.

소스 코드 공개 안내: ${name}의 소스 코드는 추후 공개할 예정입니다.
공개되면 $siteUrl/apps/$name/ 에 위치를 알려 드립니다.

[English]

A free app that runs without installing. $runTextEn
Runs on Windows 10/11 (64-bit). No .NET installation needed.
See INSTALL.txt (Korean) or the page below for first-time setup.

About and updates: $siteUrl/en/apps/$name/
Help: $siteUrl/en/help/

License: AGPL-3.0-or-later
This app is a .NET reimplementation of Atrium (Copyright (C) 2026 Gary Basin,
AGPL-3.0-or-later), so the whole app is distributed under the GNU Affero General
Public License, version 3 or later. You may copy, modify and redistribute it under
the terms of the AGPL. The full AGPL text is in the LICENSES folder.
Provided "as is", without warranty of any kind. The author is not liable for
any damages arising from its use.

Source code: the source code of $name will be published at a later date.
Its location will be announced at $siteUrl/en/apps/$name/.

See THIRD-PARTY-NOTICES.txt for the open source components included in this app.

(c) devlack
"@
    }

    if($gplAppList -contains $name)
    {
        return @"
$name $version
==============================

[한국어]

설치 없이 바로 쓰는 무료 프로그램입니다. $runTextKo
Windows 10/11 64비트에서 돌아가며 .NET을 따로 설치할 필요가 없습니다.

소개와 새 버전: $siteUrl/apps/$name/
도움말: $siteUrl/help/

라이선스: GPL-2.0-or-later
이 프로그램에는 GPL로 배포되는 mpv(libmpv)와 FFmpeg가 들어 있어, 프로그램 전체가
GNU General Public License 2.0 이상(GPL-2.0-or-later) 조건으로 배포됩니다.
GPL 조건에 따라 복사·수정·재배포할 수 있습니다. GPL 전문은 LICENSES 폴더에 있습니다.
어떤 보증도 없이 '있는 그대로' 제공되며, 사용하면서 생긴 손해에 대해 제작자는
책임지지 않습니다.

소스 코드 공개 안내: $name의 전체 소스 코드는 곧 공개할 예정입니다.
공개되면 $siteUrl/apps/$name/ 에 위치를 알려 드립니다.

[English]

A free app that runs without installing. $runTextEn
Runs on Windows 10/11 (64-bit). No .NET installation needed.

About and updates: $siteUrl/en/apps/$name/
Help: $siteUrl/en/help/

License: GPL-2.0-or-later
This app includes mpv (libmpv) and FFmpeg, which are distributed under the GPL,
so the whole app is distributed under the GNU General Public License, version 2
or later (GPL-2.0-or-later). You may copy, modify and redistribute it under the
terms of the GPL. The full GPL text is in the LICENSES folder.
Provided "as is", without warranty of any kind. The author is not liable for
any damages arising from its use.

Source code: the complete source code of $name will be published soon.
Its location will be announced at $siteUrl/en/apps/$name/.

See THIRD-PARTY-NOTICES.txt for the open source components included in this app.

(c) devlack
"@
    }

    return @"
$name $version
==============================

[한국어]

설치 없이 바로 쓰는 무료 프로그램입니다. $runTextKo
Windows 10/11 64비트에서 돌아가며 .NET을 따로 설치할 필요가 없습니다.

소개와 새 버전: $siteUrl/apps/$name/
도움말: $siteUrl/help/

무료 사용 · 무보증 · 재배포 금지
이 프로그램은 개인·회사 모두 무료로 쓸 수 있습니다. 어떤 보증도 없이 '있는 그대로'
제공되며, 사용하면서 생긴 손해에 대해 제작자는 책임지지 않습니다. 이 프로그램을
다른 곳에 다시 올리거나 나눠 주는 것(재배포), 고치거나 판매하는 것은 금지합니다.
필요한 분께는 $siteUrl/ 주소를 알려 주세요.

프로그램에 들어 있는 오픈 소스 구성 요소는 각자의 라이선스를 따릅니다.
THIRD-PARTY-NOTICES.txt와 LICENSES 폴더를 보세요.

[English]

A free app that runs without installing. $runTextEn
Runs on Windows 10/11 (64-bit). No .NET installation needed.

About and updates: $siteUrl/en/apps/$name/
Help: $siteUrl/en/help/

Free to use · No warranty · No redistribution
Free for personal and commercial use. Provided "as is", without warranty of any
kind. The author is not liable for any damages arising from its use.
Redistribution, modification and resale are prohibited. Please share a link to
$siteUrl/ instead.

Open source components included in this app follow their own licenses.
See THIRD-PARTY-NOTICES.txt and the LICENSES folder.

(c) devlack
"@
}

function Get-NoticeText([string]$name, $thirdPartyList)
{
    $builder = New-Object System.Text.StringBuilder

    [void]$builder.AppendLine("$name - Third-party notices / 오픈 소스 고지")
    [void]$builder.AppendLine('')
    [void]$builder.AppendLine('This app includes the following open source components. Each follows its own license.')
    [void]$builder.AppendLine('이 프로그램에는 아래 오픈 소스 구성 요소가 들어 있으며, 각 구성 요소는 자신의 라이선스를 따릅니다.')
    [void]$builder.AppendLine('License texts bundled with this app are in the LICENSES folder.')
    [void]$builder.AppendLine('')

    foreach($item in $thirdPartyList)
    {
        $line = '- {0} : {1}' -f $item.name, $item.license

        if($item.url) { $line += ' (' + $item.url + ')' }

        [void]$builder.AppendLine($line)
    }

    return $builder.ToString()
}

function Save-IconPng([string]$appDirectoryPath, [string]$name)
{
    $iconDirectoryPath = Join-Path $siteRootPath 'assets\icons'
    $pngPath           = Join-Path $iconDirectoryPath "$name.png"

    if(Test-Path $pngPath) { return }

    New-Item -ItemType Directory -Force $iconDirectoryPath | Out-Null

    $iconFile = Get-ChildItem $appDirectoryPath -Recurse -Filter *.ico |
        Where-Object { $_.FullName -notmatch '\\(bin|obj|publish)\\' } |
        Select-Object -First 1

    if(-not $iconFile)
    {
        Write-Warning "$name : .ico 파일이 없어 아이콘을 만들지 못했다."
        return
    }

    # ico에서 가장 큰 그림을 고른다. 256px 그림은 PNG로 들어 있어 System.Drawing.Icon이 읽지 못하므로 직접 꺼낸다.
    $bytes      = [System.IO.File]::ReadAllBytes($iconFile.FullName)
    $count      = [System.BitConverter]::ToUInt16($bytes, 4)
    $bestWidth  = 0
    $bestOffset = 0
    $bestSize   = 0

    for($index = 0; $index -lt $count; $index++)
    {
        $entry = 6 + $index * 16
        $width = [int]$bytes[$entry]

        if($width -eq 0) { $width = 256 }

        if($width -gt $bestWidth)
        {
            $bestWidth  = $width
            $bestSize   = [System.BitConverter]::ToUInt32($bytes, $entry + 8)
            $bestOffset = [System.BitConverter]::ToUInt32($bytes, $entry + 12)
        }
    }

    $icon = $null

    if($bytes[$bestOffset] -eq 0x89 -and $bytes[$bestOffset + 1] -eq 0x50)
    {
        $stream = New-Object System.IO.MemoryStream (, $bytes[$bestOffset..($bestOffset + $bestSize - 1)])
        $source = [System.Drawing.Image]::FromStream($stream)
    }
    else
    {
        $icon   = New-Object System.Drawing.Icon $iconFile.FullName, $bestWidth, $bestWidth
        $source = $icon.ToBitmap()
    }

    $target = New-Object System.Drawing.Bitmap 128, 128

    $graphics = [System.Drawing.Graphics]::FromImage($target)
    $graphics.InterpolationMode = 'HighQualityBicubic'
    $graphics.SmoothingMode     = 'AntiAlias'
    $graphics.PixelOffsetMode   = 'HighQuality'
    $graphics.Clear([System.Drawing.Color]::Transparent)
    $graphics.DrawImage($source, 0, 0, 128, 128)

    $target.Save($pngPath, [System.Drawing.Imaging.ImageFormat]::Png)

    $graphics.Dispose()
    $target.Dispose()
    $source.Dispose()

    if($icon) { $icon.Dispose() }
}

function Save-PageStub([string]$name)
{
    $stubList = @(
        @{ Path = "apps\$name.html";    Lang = 'ko'; Permalink = "/apps/$name/";    AltUrl = "/en/apps/$name/" },
        @{ Path = "en\apps\$name.html"; Lang = 'en'; Permalink = "/en/apps/$name/"; AltUrl = "/apps/$name/" }
    )

    foreach($stub in $stubList)
    {
        $path = Join-Path $siteRootPath $stub.Path

        if(Test-Path $path) { continue }

        New-Item -ItemType Directory -Force (Split-Path -Parent $path) | Out-Null

        $text = "---`nlayout: app`napp: $name`nlang: $($stub.Lang)`npermalink: $($stub.Permalink)`nalt_url: $($stub.AltUrl)`n---`n"

        [System.IO.File]::WriteAllText($path, $text, $utf8NoBom)
    }
}

#endregion

$releaseTable    = Read-JsonTable $releaseFilePath
$thirdPartyTable = Read-JsonTable $thirdPartyFilePath

$appDirectoryList = Get-ChildItem $utilityRootPath -Directory |
    Where-Object { $excludeNameList -notcontains $_.Name } |
    Where-Object { -not $App -or $_.Name -eq $App } |
    Sort-Object Name

if($App -and -not $appDirectoryList)
{
    throw "앱 폴더를 찾지 못했다: $App"
}

New-Item -ItemType Directory -Force $workDirectoryPath | Out-Null

$summaryList = New-Object System.Collections.ArrayList

foreach($appDirectory in $appDirectoryList)
{
    $name        = $appDirectory.Name
    $exeNameList = @($name)

    if($exeNameTable.ContainsKey($name)) { $exeNameList = $exeNameTable[$name] }

    $exePathList = @($exeNameList | ForEach-Object { Join-Path $appDirectory.FullName "publish\$($exeDirectoryTable[$_])$_.exe" })

    if($exePathList | Where-Object { -not (Test-Path $_) })
    {
        Write-Host "건너뜀 (publish exe 없음): $name"
        continue
    }

    #region 버전·zip 이름

    $projectFile = Get-ChildItem $appDirectory.FullName -Recurse -Filter "$($exeNameList[0]).csproj" |
        Where-Object { $_.FullName -notmatch '\\(bin|obj|publish)\\' } |
        Select-Object -First 1

    $version = '1.0.0'
    $match   = $null

    if($projectFile)
    {
        $match = [regex]::Match([System.IO.File]::ReadAllText($projectFile.FullName), '<Version>([^<]+)</Version>')

        if($match.Success) { $version = $match.Groups[1].Value.Trim() }
    }

    # csproj에 버전이 없으면 앱 폴더의 Directory.Build.props에서 읽는다 (BigAtrium).
    $propsFilePath = Join-Path $appDirectory.FullName 'Directory.Build.props'

    if(-not ($match -and $match.Success) -and (Test-Path $propsFilePath))
    {
        $match = [regex]::Match([System.IO.File]::ReadAllText($propsFilePath), '<Version>([^<]+)</Version>')

        if($match.Success) { $version = $match.Groups[1].Value.Trim() }
    }

    $tag     = "$name-v$version"
    $zipName = "$name-$version-win-x64.zip"
    $zipPath = Join-Path $workDirectoryPath $zipName

    #endregion

    #region zip 만들기 (exe + README.txt + THIRD-PARTY-NOTICES.txt + LICENSES\)

    $stagePath = Join-Path $workDirectoryPath $name

    if(Test-Path $stagePath) { Remove-Item -Recurse -Force $stagePath }
    if(Test-Path $zipPath)   { Remove-Item -Force $zipPath }

    New-Item -ItemType Directory -Force (Join-Path $stagePath 'LICENSES') | Out-Null

    Copy-Item $exePathList $stagePath

    $thirdPartyList = Get-ThirdPartyList $appDirectory.FullName

    [System.IO.File]::WriteAllText((Join-Path $stagePath 'README.txt'), (Get-ReadmeText $name $version $exeNameList).Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8Bom)
    [System.IO.File]::WriteAllText((Join-Path $stagePath 'THIRD-PARTY-NOTICES.txt'), (Get-NoticeText $name $thirdPartyList).Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8Bom)

    foreach($licenseFile in (Get-LicenseFileList $appDirectory.FullName))
    {
        $targetName = $licenseFile.Name

        # FFMPEG\LICENSE.txt는 이름만으로 무엇의 전문인지 알 수 없어 이름을 바꿔 넣는다.
        if($licenseFile.Directory.Name -eq 'FFMPEG') { $targetName = 'FFMPEG-LGPL-3.0-LICENSE.txt' }

        Copy-Item $licenseFile.FullName (Join-Path (Join-Path $stagePath 'LICENSES') $targetName)
    }

    if($gplAppList -contains $name)
    {
        Copy-Item $gplLicenseFilePath (Join-Path $stagePath 'LICENSES')
    }

    # BigPDF는 PDFium 구성 요소마다 라이선스 전문이 필요해 앱에 내장한 전체 고지(도움말 > 오픈 소스 라이선스와 같은 내용)를 그대로 넣는다.
    if($name -eq 'BigPDF')
    {
        Copy-Item (Join-Path $appDirectory.FullName 'BigPDF\RESOURCE\THIRD-PARTY-NOTICES.txt') (Join-Path (Join-Path $stagePath 'LICENSES') 'BigPDF-THIRD-PARTY-LICENSES.txt')
    }

    # BigOrca : 앱 폴더의 고지(Orca MIT·BSD-2-Clause 조건 전문)와 BigPDF와 같은 버전의 PDFium 구성 요소 전문 (BigPDF 내장 고지에서 PDFium 부분만 옮긴 파일)
    if($name -eq 'BigOrca')
    {
        Copy-Item (Join-Path $appDirectory.FullName 'THIRD-PARTY-NOTICES.txt') (Join-Path (Join-Path $stagePath 'LICENSES') 'BigOrca-THIRD-PARTY-LICENSES.txt')
        Copy-Item (Join-Path $PSScriptRoot 'licenses\PDFium-THIRD-PARTY-LICENSES.txt') (Join-Path $stagePath 'LICENSES')
    }

    # BigAtrium : AGPL 전문과 앱 폴더의 NOTICE·구성 요소 고지 전문, 첫 설정 안내
    if($name -eq 'BigAtrium')
    {
        Copy-Item (Join-Path $appDirectory.FullName 'LICENSE') (Join-Path (Join-Path $stagePath 'LICENSES') 'AGPL-3.0-LICENSE.txt')
        Copy-Item (Join-Path $appDirectory.FullName 'NOTICE') (Join-Path (Join-Path $stagePath 'LICENSES') 'BigAtrium-NOTICE.txt')
        Copy-Item (Join-Path $appDirectory.FullName 'THIRD-PARTY-NOTICES.txt') (Join-Path (Join-Path $stagePath 'LICENSES') 'BigAtrium-THIRD-PARTY-LICENSES.txt')
        Copy-Item (Join-Path $appDirectory.FullName 'INSTALL.txt') $stagePath
    }

    # BigQR·BigBarCode는 libzueci BSD-3-Clause 조건 전문과 Apache-2.0 전문이 든 앱 내장 고지(도움말 > 타사 라이선스와 같은 내용)를 그대로 넣는다.
    if(@('BigQR', 'BigBarCode') -contains $name)
    {
        Copy-Item (Join-Path $appDirectory.FullName "$name\RESOURCE\THIRD-PARTY-NOTICES.txt") (Join-Path (Join-Path $stagePath 'LICENSES') "$name-THIRD-PARTY-LICENSES.txt")
    }

    # BigMetronome은 bmetr·NAudio의 MIT 전문이 든 앱 내장 고지(도움말 > 자료 출처와 라이선스와 같은 내용)를 그대로 넣는다.
    if($name -eq 'BigMetronome')
    {
        Copy-Item (Join-Path $appDirectory.FullName 'BigMetronome\RESOURCE\THIRD-PARTY-NOTICES.txt') (Join-Path (Join-Path $stagePath 'LICENSES') 'BigMetronome-THIRD-PARTY-LICENSES.txt')
    }

    # BigOTP는 BigQR과 같은 ZXingCpp 0.5.4를 써서 libzueci BSD-3-Clause 조건 전문과 Apache-2.0 전문을 넣는다 (BigQR 내장 고지에서 ZXing 부분만 옮긴 파일).
    if($name -eq 'BigOTP')
    {
        Copy-Item (Join-Path $PSScriptRoot 'licenses\ZXingCpp-THIRD-PARTY-LICENSES.txt') (Join-Path $stagePath 'LICENSES')
    }

    # BigRegex는 내장한 Python 런타임 zip의 LICENSE.txt(PSF 라이선스와 함께 든 구성 요소·Microsoft 배포 조건)를 그대로 넣는다.
    if($name -eq 'BigRegex')
    {
        $runtimeArchive = [System.IO.Compression.ZipFile]::OpenRead((Join-Path $appDirectory.FullName 'BigRegexLibrary\RESOURCE\PythonRuntime.zip'))

        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($runtimeArchive.GetEntry('LICENSE.txt'), (Join-Path (Join-Path $stagePath 'LICENSES') 'BigRegex-Python-LICENSE.txt'))

        $runtimeArchive.Dispose()
    }

    # BigImageConvert : libvips LGPL-3.0 전문과 NetVips.Native 패키지의 구성 요소 고지
    if($name -eq 'BigImageConvert')
    {
        Copy-Item $lgplLicenseFilePath (Join-Path (Join-Path $stagePath 'LICENSES') 'libvips-LGPL-3.0-LICENSE.txt')
        Copy-Item $libvipsNoticeFilePath (Join-Path (Join-Path $stagePath 'LICENSES') 'libvips-THIRD-PARTY-NOTICES.txt')
    }

    # BigOCR : opencv_videoio_ffmpeg의 LGPL-2.1 전문과 ONNX Runtime 패키지의 구성 요소 고지
    if($name -eq 'BigOCR')
    {
        Copy-Item $lgpl21LicenseFilePath (Join-Path (Join-Path $stagePath 'LICENSES') 'FFMPEG-LGPL-2.1-LICENSE.txt')
        Copy-Item $onnxNoticeFilePath (Join-Path (Join-Path $stagePath 'LICENSES') 'onnxruntime-ThirdPartyNotices.txt')
    }

    if($name -eq 'BigRailway')
    {
        Copy-Item $odblLicenseFilePath (Join-Path $stagePath 'LICENSES')
        New-Item -ItemType Directory -Force (Join-Path $stagePath 'DATA') | Out-Null
        Copy-Item $railwayDataFilePath (Join-Path $stagePath 'DATA')
    }

    # BigSky·BigRoom : OSM(ODbL)·Stellarium(CC BY-SA) 파생 자료 파일과 ODbL 전문
    if(@('BigSky', 'BigRoom') -contains $name)
    {
        Copy-Item $odblLicenseFilePath (Join-Path $stagePath 'LICENSES')
        New-Item -ItemType Directory -Force (Join-Path $stagePath 'DATA') | Out-Null

        foreach($dataFileName in @('TimeZoneBoundary.bin', 'Constellation.bin', 'Star.bin'))
        {
            Copy-Item (Join-Path $utilityRootPath "BigSky\BigSkyLibrary\DATA\$dataFileName") (Join-Path $stagePath 'DATA')
        }
    }

    # Compress-Archive(PS 5.1)는 zip 안 경로를 역슬래시로 써서 다른 압축 프로그램에서 폴더가 깨진다. 항목을 직접 '/'로 넣는다.
    $archive = [System.IO.Compression.ZipFile]::Open($zipPath, 'Create')

    foreach($file in (Get-ChildItem $stagePath -Recurse -File))
    {
        $entryName = $file.FullName.Substring($stagePath.Length + 1).Replace('\', '/')

        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, $entryName, 'Optimal')
    }

    $archive.Dispose()

    $zipFile = Get-Item $zipPath
    $sha256  = (Get-FileHash $zipPath -Algorithm SHA256).Hash.ToLower()

    #endregion

    if($WhatIf)
    {
        $archive   =[System.IO.Compression.ZipFile]::OpenRead($zipPath)
        $entryList = ($archive.Entries | ForEach-Object { $_.FullName }) -join ', '
        $archive.Dispose()

        [void]$summaryList.Add([pscustomobject]@{ App = $name; Zip = $zipName; MB = [math]::Round($zipFile.Length / 1MB, 1); Entries = $entryList })
        continue
    }

    #region GitHub Releases 업로드

    $view = Invoke-Gh @('release', 'view', $tag, '-R', $repository)

    if($view.ExitCode -eq 0 -and -not $Force)
    {
        Write-Host "건너뜀 (이미 올라감, 덮어쓰려면 -Force): $tag"
        Save-IconPng $appDirectory.FullName $name
        Save-PageStub $name
        $thirdPartyTable[$name] = $thirdPartyList
        continue
    }

    if($view.ExitCode -eq 0)
    {
        $result = Invoke-Gh @('release', 'upload', $tag, $zipPath, '--clobber', '-R', $repository)
    }
    else
    {
        $notesPath = Join-Path $workDirectoryPath "$name-notes.md"
        $terms     = '무료 사용 · 무보증 · 재배포 금지 / Free to use · No warranty · No redistribution'

        if($gplAppList -contains $name)
        {
            $terms = "GPL-2.0-or-later (mpv·FFmpeg 포함) · 무보증 / No warranty`n`n소스 코드는 곧 공개할 예정입니다. / The source code will be published soon."
        }

        if($agplAppList -contains $name)
        {
            $terms = "AGPL-3.0-or-later (Atrium 재구현 / reimplementation of Atrium) · 무보증 / No warranty`n`n소스 코드는 추후 공개할 예정입니다. / The source code will be published at a later date."
        }

        $notes     = "**$name $version** (Windows 10/11 64-bit)`n`n- 소개 / About: $siteUrl/apps/$name/ · $siteUrl/en/apps/$name/`n- SHA-256 (zip): ``$sha256```n`n$terms`n"

        [System.IO.File]::WriteAllText($notesPath, $notes, $utf8NoBom)

        $result = Invoke-Gh @('release', 'create', $tag, $zipPath, '-R', $repository, '--title', "$name $version", '--notes-file', $notesPath)
    }

    if($result.ExitCode -ne 0)
    {
        throw "$name 업로드 실패:`n$($result.Output)"
    }

    #endregion

    $releaseTable[$name] = [ordered]@{
        version  = $version
        zip      = $zipName
        size     = $zipFile.Length
        sha256   = $sha256
        url      = "https://github.com/$repository/releases/download/$tag/$zipName"
        released = (Get-Date).ToString('yyyy-MM-dd')
    }

    $thirdPartyTable[$name] = $thirdPartyList

    # 중간에 실패해도 올린 것까지는 기록이 남도록 앱마다 저장한다.
    Write-JsonTable $releaseFilePath $releaseTable
    Write-JsonTable $thirdPartyFilePath $thirdPartyTable

    Save-IconPng $appDirectory.FullName $name
    Save-PageStub $name

    Write-Host "올림: $tag ($([math]::Round($zipFile.Length / 1MB, 1))MB)"
}

if($WhatIf)
{
    $summaryList | Format-Table -AutoSize -Wrap
    Write-Host "앱 $($summaryList.Count)개 (업로드하지 않음). zip 위치: $workDirectoryPath"
    return
}

Write-JsonTable $releaseFilePath $releaseTable
Write-JsonTable $thirdPartyFilePath $thirdPartyTable

Write-Host "완료: _data\releases.json ($($releaseTable.Count)개), _data\thirdparty.json"
