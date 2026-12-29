# The kernel's own macb driver with ./macb-tx-stalls.patch, built on its own
# as macb_rp1, so the rest of the kernel still comes from cache.nixos.org.
# It needs a name of its own, as nixpkgs builds macb into the kernel.
{
  kernel,
  kernelModuleMakeFlags,
  stdenv,
}:
stdenv.mkDerivation {
  pname = "macb-rp1";
  inherit (kernel) version src;

  patches = [ ./macb-tx-stalls.patch ];

  nativeBuildInputs = kernel.moduleBuildDependencies;
  hardeningDisable = [
    "format"
    "pic"
  ];

  # Only the driver's folder, as unpacking the whole kernel is slow
  unpackPhase = ''
    runHook preUnpack
    mkdir source
    tar -xf "$src" -C source --strip-components=1 --wildcards \
      '*/drivers/net/ethernet/cadence/*'
    cd source
    runHook postUnpack
  '';

  # The -D renames macb_driver_init to macb_rp1_driver_init. Under its old
  # name, the initcall_blacklist that stops the built-in driver would stop
  # this one too.
  preBuild = ''
    cd drivers/net/ethernet/cadence
    cat > Makefile <<EOF
    obj-m := macb_rp1.o
    macb_rp1-y := macb_main.o macb_ptp.o
    ccflags-y := -Dmacb_driver=macb_rp1_driver
    EOF
    makeFlagsArray+=("M=$PWD")
  '';

  makeFlags = kernelModuleMakeFlags ++ [
    "-C"
    "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "INSTALL_MOD_PATH=${placeholder "out"}"
  ];
  enableParallelBuilding = true;
  buildFlags = [ "modules" ];
  installTargets = [ "modules_install" ];

  meta = {
    inherit (kernel.meta) license platforms;
    description = "Raspberry Pi 5 Ethernet driver with Raspberry Pi's fixes for transmit stalls";
  };
}
