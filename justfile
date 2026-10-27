[group('helix')]
install-forge:
    cd helix && cargo xtask steel

[group('helix')]
install-helix:
    cd helix && HELIX_DISABLE_AUTO_GRAMMAR_BUILD=true cargo install \
        --profile opt \
        --config 'build.rustflags="-C target-cpu=native"' \
        --path helix-term \
        --locked

[group('helix')]
install-helix-plugins: install-hx-plugin-config install-hx-plugin-forest install-hx-plugin-oil install-hx-plugin-showkeys

[group('helix')]
install-hx-plugin-config:
    forge pkg install --git https://github.com/mattwparas/helix-config.git

[group('helix')]
install-hx-plugin-forest:
    forge pkg install --git https://github.com/Ra77a3l3-jar/forest.hx.git

[group('helix')]
install-hx-plugin-oil:
    forge pkg install --git https://github.com/Ra77a3l3-jar/oil.hx.git

[group('helix')]
install-hx-plugin-showkeys:
    forge pkg install --git https://github.com/HeitorAugustoLN/showkeys.hx.git

rustowl_toolchain := "nightly-2026-01-16"

[group('helix')]
install-rustowl:
    rustup toolchain install {{rustowl_toolchain}} --profile minimal \
        --component rust-src,rustc-dev,llvm-tools
    cargo +{{rustowl_toolchain}} install rustowl --locked

install-dotfiles:
    stow .

uninstall-dotfiles:
    stow -D .
