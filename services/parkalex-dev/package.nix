# The static site from github:alx-alexpark/parkalex.dev-ng. Unlike on Vercel, jampack
# doesn't run after Astro: it spends over 10 minutes re-encoding the gallery, and
# would again whenever nixpkgs changes something this is built with.
{
  lib,
  stdenv,
  fetchYarnDeps,
  yarnConfigHook,
  yarnBuildHook,
  nodejs,
  node-gyp,
  python3,
  pkg-config,
  vips,
  ibm-plex,
  cctools,
  src,
}:
let
  plex = ibm-plex.override { families = [ "mono" ]; };
in
stdenv.mkDerivation {
  pname = "parkalex-dev";
  version = src.shortRev or "dirty";
  inherit src;

  # Changes with the site's yarn.lock; a failed build prints the new one
  yarnOfflineCache = fetchYarnDeps {
    yarnLock = "${src}/yarn.lock";
    hash = "sha256-u0GVCmLrarBpxUF4kzkqJp2wiT1+ucPD9ddM4JvB4lw=";
  };

  nativeBuildInputs = [
    yarnConfigHook
    yarnBuildHook
    nodejs
    # for sharp
    node-gyp
    python3
    pkg-config
  ]
  # so it can be tried on a Mac too
  ++ lib.optional stdenv.hostPlatform.isDarwin cctools.libtool;
  buildInputs = [ vips ];

  # The preview images' fallback font is normally downloaded during the build. And
  # Vercel's analytics only exist on Vercel.
  postPatch = ''
    substituteInPlace src/utils/generateOgImages.tsx --replace-fail \
      'const fetchFallbackFont = async (variant: "regular" | "bold") => {' \
      'const fetchFallbackFont = async (variant: "regular" | "bold") => {
        return loadLocalFont(path.relative(fontDir, variant === "bold" ? process.env.PLEX_BOLD! : process.env.PLEX_REGULAR!));'
    substituteInPlace src/layouts/Layout.astro --replace-fail '<Analytics />' ""
    # the commit in the footer; there's no .git here
    substituteInPlace src/components/Footer.astro --replace-fail \
      'git rev-parse --short HEAD' 'echo ${src.shortRev or "dirty"}'
  '';

  # Astro's image library, which otherwise downloads a prebuilt binary. This version
  # is older than libvips' loader for Ultra HDR photos (JPEGs from Pixels), and calls
  # them unsupported unless told they're JPEGs.
  preBuild = ''
    export HOME=$TMPDIR
    substituteInPlace node_modules/sharp/src/common.cc --replace-fail \
      '{ "VipsForeignLoadJpegBuffer", ImageType::JPEG },' \
      '{ "VipsForeignLoadJpegBuffer", ImageType::JPEG },
        { "VipsForeignLoadUhdrBuffer", ImageType::JPEG },'
    (cd node_modules/sharp && node-gyp rebuild --nodedir=${nodejs})
  '';

  env = {
    ASTRO_TELEMETRY_DISABLED = "1";
    PLEX_REGULAR = "${plex}/share/fonts/opentype/IBMPlexMono-Regular.otf";
    PLEX_BOLD = "${plex}/share/fonts/opentype/IBMPlexMono-Bold.otf";
  };

  yarnBuildScript = "astro";
  yarnBuildFlags = [ "build" ];

  installPhase = ''
    runHook preInstall
    # Astro's redirects are pages pointing at the full address, which would leave the
    # onion
    find dist -name index.html -exec \
      sed -i -E 's#(content="0;url=|<a href=")https://parkalex.dev/#\1/#g' {} +
    cp -r dist $out
    runHook postInstall
  '';
}
