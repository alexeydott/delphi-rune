# Maintaining the private desktop SDK contract

`rune_bridge_contract.json` is the canonical contract for the currently matched
Rust, C, Delphi and Free Pascal SDK. It specifies the C signatures, callbacks,
status codes and record layout, and the JSON/XML wire formats and semantics.
It is an **interface identity**: it is not a DLL content hash, signature of a
publisher, product version or test of local GPU/codec availability.

## Loading

Before calling any application entry point, resolve `rune_bridge_sdk_contract_v1`
and call it with 32 writable bytes. On success compare **all 32 raw bytes** with
the generated constant. A null output returns `-1`; a non-null short output
returns `-8` without modifying it. A larger capacity still writes only 32 bytes.
Do not pass the result to string functions. Resolve every application export
before creating a host. Reject a missing function or mismatched identity; do
not fall back to older signatures. The four stress/benchmark exports are
verified in the complete shipping library, but ordinary applications need not
load them. The native bootstrap is stateless: checking/constraining use of the
loaded library is the client's responsibility.

## Changing the contract

1. Edit the canonical manifest when a public signature, layout, event, schema,
   value unit, ownership rule or documented observable semantics changes.
   Keep the manifest’s current wire semantics when fixing an implementation
   that failed to honor them. Internal refactors and platform-specific builds
   must not change the identifier.
2. Update the implementation, C header where applicable, Delphi/FPC SDK,
   demos, docs and relevant positive/negative tests in the same change.
3. At the repository root run `python -B tools/generate_sdk_contract.py`
   explicitly and check in its four outputs: `src/sdk_contract_generated.rs`,
   `include/rune_bridge_contract.h`, `include/rune_bridge_exports.inc`, and
   `delphi/RuneSdkContract.inc`. The latter contains a byte array and a
   printable ID; the C X-macro list is shared by the declarations and loader.
4. Run `python -B tools/generate_sdk_contract.py --check` and
   `python -B tests/acceptance/test_sdk_contract_generator.py`. Check mode
   never repairs generated files. It compares current native C declarations
   and selected Serde fields and tags as well as output projections; compiler
   and consumer tests are still required for behavioral rules. The
   maintainer-only `--check-public` option verifies just the generated headers
   and Pascal include. `--list-exports app`, `--list-exports diagnostic` and
   `--print-digest` are read-only.
5. On each supported platform, verify the built library and exercise the
   extracted SDK with independent C and Pascal consumers. A missing stamp,
   wrong stamp or missing required symbol must be rejected before host use.
   Runtime requirements such as GPU rendering or H.264 decoding are checked
   on that machine and are not negotiated as alternative ABI profiles.

The identity is SHA-256 of the UTF-8 bytes of the *whole manifest* as compact
JSON, recursively sorted by object key, with Unicode characters left unescaped,
no BOM and no final newline. Arrays keep their declared order; duplicate
object keys and non-integer numeric literals are rejected. The reference
serializer is `json.dumps(obj, sort_keys=True, ensure_ascii=False,
separators=(',', ':'), allow_nan=False).encode('utf-8')`. Whitespace,
indentation, object-key order and checkout line endings do not affect the ID.
