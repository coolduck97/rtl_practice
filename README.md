# rtl_practice

RTL design and verification practice workspace.

This repository is intended to collect small RTL labs and larger practice projects in one place. Each project keeps its own `rtl/`, `tb/`, `docs/`, and `scripts/` folders when applicable.

## Projects

| Project | Description |
| --- | --- |
| `first_counter/` | Basic counter RTL practice. |
| `apb_slave_lab/` | APB slave/master interface practice. |
| `async_fifo_lab/` | Asynchronous FIFO implementation and testbench. |
| `image_compressor_arch/` | Image compressor architecture exploration. |
| `odc/` | ODC image compression/decompression RTL project with C model and references. |

## Recommended Project Layout

```text
project_name/
├── docs/       # Specs, notes, verification plans
├── rtl/        # Synthesizable RTL
├── tb/         # Testbenches and verification helpers
├── scripts/    # Run scripts and automation
├── sim/        # Simulation filelists or Makefiles
└── README.md   # Project-specific usage notes
```

## Git Policy

Track source files, specs, scripts, and small reference data needed to reproduce results.

Do not track generated simulation output, waveforms, virtual environments, local secrets, or compiled binaries.

Some existing lab folders currently contain their own `.git` directories. If `rtl_practice` is managed as one parent GitHub repository, those nested Git repositories should eventually be removed or converted to submodules intentionally.
