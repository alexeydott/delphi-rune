# Ribbon gallery sources

The four `ribbon-sample-{inspection,publication,drafting,records}.xml` documents
are original examples authored for this project: inspection/ROI, document editing,
CAD drafting, and records/query workflows. Their Delphi handlers demonstrate
state changes, dynamic data, locking and visibility, not the underlying domain
applications. A fifth authored `ribbon-sample-icons.xml` is a private-font and inline SVG icon studio. The sixth, `ribbon-sample-surfaces.xml`, is an original studio proof example: its three inline SVG tiles and one 32 x 24 RGBA PNG were drawn for this project. The undo entries and recent-document titles are fictional. No MFC bitmap or third-party artwork is included in this sample.

The `ribbon-sample-mfc-*.mfcribbon-ms` files are byte-exact public MFC Ribbon
resources, with their respective original license notices alongside. The
corresponding `.xml` files are deterministic adaptations to the supported
Rune RibbonX dialect. For FbxModelViewer, the Gallery applies English captions to
the imported model; the exact Japanese XML and JSON converter output are kept
under `tests/fixtures/mfc-ribbon-fbx/` in the source checkout. The other three
MFC examples include their raw converter reports here. The JSON reports identify projections and unsupported
controls and resource metadata. They are interface examples, not ports of the
original application logic or original artwork. The project does not build or
execute any foreign C++ code. A clicked command is logged locally in the gallery.

| Key | Exact upstream source | License | Original SHA-256 |
| --- | --- | --- | --- |
| mfc-fbx | [FbxModelViewer](https://github.com/sygh-JP/FbxModelViewer/blob/9d48415323a968d69fadb6fe1812a8093ab41701/FbxModelMonitor/res/ribbon1.mfcribbon-ms) | [MIT](https://github.com/sygh-JP/FbxModelViewer/blob/9d48415323a968d69fadb6fe1812a8093ab41701/LICENSE.txt) | `bf3c28aad96dee0fcd6294a18464193f9e8dde3b03dd93775e24d397e0751c30` |
| mfc-bim | [BIM Viewer tutorial](https://github.com/techsoft3d/bim_viewer_tutorial/blob/5f1226f6cbb2d9007510d29a28553b2527e41ec7/res/ribbon.mfcribbon-ms) | [MIT](https://github.com/techsoft3d/bim_viewer_tutorial/blob/5f1226f6cbb2d9007510d29a28553b2527e41ec7/LICENSE) | `bb5ce4fff1ad12bbb4874f7e9940b279104b9c65239a58ea82db9e4fd06aa787` |
| mfc-tulip | [Tulip](https://github.com/pmachapman/Tulip/blob/439373b12322fc40005839f8ee848384483cc010/res/ribbon.mfcribbon-ms) | [Unlicense](https://github.com/pmachapman/Tulip/blob/439373b12322fc40005839f8ee848384483cc010/LICENSE.md) | `c18b30bbd5702b51c53696a8f3ba3d0fa7bdbdfe098948afdcd673845a9cf195` |
| mfc-gadgets | [Microsoft RibbonGadgets](https://github.com/microsoft/VCSamples/blob/9e1d4475555b76a17a3568369867f1d7b6cc6126/VC2010Samples/MFC/Visual%20C%2B%2B%202008%20Feature%20Pack/RibbonGadgets/res/RibbonGadgets.mfcribbon-ms) | [MIT](https://github.com/microsoft/VCSamples/blob/9e1d4475555b76a17a3568369867f1d7b6cc6126/license.txt) | `3ce5f324a1335e35ec070b24d4a072c89d4a07ef90c4ce2c7183c8f08eee0c93` |

The linked MFC-roilib example has no verified redistribution license and is
not included in the repository or distributable samples. It was tested locally
using the same converter; a user can obtain their own copy and convert it.

Reproduce an adaptation with the standalone Pascal converter from the Win64 package (no Python or Rune DLL required):

```powershell
build/win64/MfcRibbonToRibbonX.exe examples/pascal/RuneRibbonGallery/samples/ribbon-sample-mfc-fbx.mfcribbon-ms -o Fbx.converted.xml --report Fbx.report.json --show-contexts
# The direct import preserves the original Japanese labels.
build/win64/RuneRibbonGallery.exe --xml Fbx.converted.xml
# The Gallery ships this English projection. This offline authoring step
# changes only 64 captions; IDs, callbacks and resources stay the same.
python -B tools/localize_fbx_gallery.py Fbx.converted.xml Fbx.english.xml
build/win64/RuneRibbonGallery.exe --xml Fbx.english.xml
```

MFC resource IDs and sprite indices are not Office imageMso identifiers. No
original third-party bitmaps are included: the reports retain all 55 native
strip references. A small exact command-name whitelist uses local semantic
symbols for standard commands, not guessed original artwork.

The samples use actual Rune Quick Access references, Backstage pages and
context groups. The galleries, color palettes and Undo list do not invent
thumbnails, swatches or application history. The checked-in XML uses
`--show-contexts` for inspection; default conversions leave context groups
hidden for the Delphi owner to reveal. For the resolver contract and remaining
conversion limits, see `docs/RIBBON-MFC-RESOURCES.md` from the root of the source checkout or the installed demo package.
