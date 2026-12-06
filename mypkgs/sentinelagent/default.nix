{
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  zlib,
  gcc-unwrapped,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "sentinelone";
  version = "26.1.1.31";

  src = "./sentinelagent_${finalAttrs.version}_amd64.deb";

  unpackPhase = ''
    runHook preUnpack

    dpkg-deb -x ${finalAttrs.src} .

    runHook postUnpack
  '';

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
  ];

  buildInputs = [
    zlib
    gcc-unwrapped
  ];

  installPhase = ''
    mkdir -p $out/opt/
    mkdir -p $out/cfg/
    mkdir -p $out/bin/

    cp -r opt/* $out/opt

    ln -s $out/opt/sentinelone/bin/sentinelone-agent $out/bin/sentinelone-agent
    ln -s $out/opt/sentinelone/bin/sentinelone-watchdog $out/bin/sentinelone-watchdog
    ln -s $out/opt/sentinelone/lib $out/lib
  '';

  # libbpf.so and sentinelctl are left completely unpatched (the agent verifies
  # their signatures). libbpf.so needs libelf.so.0, the SONAME of the bundled
  # libelf.so that the agent loads first, and libz.so.1 (LD_LIBRARY_PATH in
  # the service).
  dontAutoPatchelf = true;
  dontPatchELF = true;

  postFixup = ''
    shopt -s extglob
    addAutoPatchelfSearchPath $out/opt/sentinelone/lib
    autoPatchelf \
      $out/opt/sentinelone/!(bin|lib) \
      $out/opt/sentinelone/lib/!(libbpf.so) \
      $out/opt/sentinelone/bin/!(sentinelctl)
  '';
})
