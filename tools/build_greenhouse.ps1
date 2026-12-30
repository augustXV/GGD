$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$crate = Join-Path $root 'native/greenhouse'
$local = Join-Path $root '.godot/rust'
$oldCargo, $oldRustup, $oldPath = $env:CARGO_HOME, $env:RUSTUP_HOME, $env:PATH
try {
    if (Test-Path "$local/cargo/bin/cargo.exe") {
        $env:CARGO_HOME = "$local/cargo"
        $env:RUSTUP_HOME = "$local/rustup"
        $env:PATH = "$env:CARGO_HOME/bin;$env:PATH"
    }
    cargo build --locked --release --manifest-path "$crate/Cargo.toml" --target-dir "$crate/target"
    if ($LASTEXITCODE) { throw 'Greenhouse build failed' }
} finally {
    $env:CARGO_HOME, $env:RUSTUP_HOME, $env:PATH = $oldCargo, $oldRustup, $oldPath
}
$bin = Join-Path $root 'native/bin'
New-Item -ItemType Directory -Force $bin | Out-Null
Copy-Item "$crate/target/release/greenhouse.dll" $bin
Copy-Item "$crate/greenhouse.gdextension.in" "$bin/greenhouse.gdextension"
