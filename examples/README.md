# Examples and demos

All runnable sample applications live here, grouped by source language. Build from the repository root unless an example explicitly says otherwise.

| Directory | Purpose |
| --- | --- |
| [pascal/](pascal/) | Delphi and Free Pascal demos, including controller, native VCL/FMX/LCL integration, form projection, Ribbon and comparative benchmarks. |
| [c/](c/README.md) | Minimal native C ABI client and checked dynamic loading. |
| [rust/](rust/) | Native Rune comparison, animation and sign catalogue applications, plus the bridge-linked virtualized render stress application. |

Start with [the SDK quick start](../docs/PRIVATE-SDK.md) or [the controller guide](../docs/HOST-CONTROLLER.md). See [development and build instructions](../docs/DEVELOPMENT.md) for all demo build commands. The scripts and methodologies for measuring performance remain in [benchmarks/](../benchmarks/); independent acceptance fixtures remain in [tests/](../tests/). Reusable Pascal SDK units live in [delphi/](../delphi/); the C ABI headers are in [include/](../include/).

The repository's own Rust and Pascal examples are under [PolyForm Noncommercial 1.0.0](../LICENSE), with a separate [commercial licensing contact](../COMMERCIAL-LICENSE.md). The C examples, imported Ribbon material, fonts and other resources are excluded; see [NOTICE](../NOTICE) and [third-party notices](../THIRD_PARTY_NOTICES.md). For optional Pascal compiler defines, use the [SDK guide](../docs/PRIVATE-SDK.md#optional-pascal-compiler-definitions).
