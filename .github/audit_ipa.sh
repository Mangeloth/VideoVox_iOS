#!/bin/bash
# Revisa el .app antes de empaquetar: todo lo que Sideloadly necesita para firmarlo e instalarlo en iOS 12+.
# Uso: audit_ipa.sh ruta/App.app   — escribe el informe en audit.txt y como anotaciones de GitHub.
APP="$1"; OUT=audit.txt; FAIL=0; : > $OUT
ok()   { echo "OK    · $*" >> $OUT; }
bad()  { echo "FALLA · $*" >> $OUT; FAIL=1; }
warn() { echo "OJO   · $*" >> $OUT; }
P() { /usr/libexec/PlistBuddy -c "Print $1" "$APP/Info.plist" 2>/dev/null; }
EXE=$(P CFBundleExecutable); BIN="$APP/$EXE"
plutil -lint "$APP/Info.plist" >/dev/null && ok "Info.plist válido" || bad "Info.plist dañado"
echo "Identificador: $(P CFBundleIdentifier) · versión $(P CFBundleShortVersionString) ($(P CFBundleVersion))" >> $OUT
[ "$(P MinimumOSVersion)" = "12.0" ] && ok "iOS mínimo 12.0" || bad "iOS mínimo es $(P MinimumOSVersion), debe ser 12.0"
FAM=$(P UIDeviceFamily | tr -d ' \n'); [[ "$FAM" == *1*2* ]] && ok "iPhone y iPad" || bad "familia de equipos: $FAM"
ARCH=$(lipo -archs "$BIN"); [ "$ARCH" = "arm64" ] && ok "arquitectura arm64 (iPhone 6, iPad mini 2 y nuevos)" || warn "arquitecturas: $ARCH"
MINOS=$(otool -l "$BIN" | awk '/LC_BUILD_VERSION/{f=1} f&&/minos/{print $2; exit} /LC_VERSION_MIN_IPHONEOS/{g=1} g&&/version/{print $2; exit}')
[ "$MINOS" = "12.0" ] && ok "binario compilado para iOS 12.0" || bad "binario pide iOS $MINOS"
# Bibliotecas que no existen en iOS 12: si están ligadas fuerte, la app se cierra al abrir en iPhone 6 / iPad mini 2.
STRONG=0
for L in SwiftUI Combine CryptoKit UniformTypeIdentifiers AppTrackingTransparency LinkPresentation libswift_Concurrency WidgetKit; do
  otool -l "$BIN" | grep -B0 -A3 "LC_LOAD_DYLIB" | grep -q "$L" && { bad "liga fuerte a $L (no existe en iOS 12)"; STRONG=1; }
done
[ $STRONG = 0 ] && ok "sin bibliotecas que falten en iOS 12 (o solo ligadas débilmente)"
WEAK=$(otool -l "$BIN" | grep -A3 LC_LOAD_WEAK_DYLIB | grep name | awk '{print $2}' | xargs -n1 basename 2>/dev/null | tr '\n' ' ')
[ -n "$WEAK" ] && echo "Ligadas débilmente (bien, se usan solo si existen): $WEAK" >> $OUT
[ -d "$APP/_CodeSignature" ] && warn "trae una firma; Sideloadly la reemplaza" || ok "sin firmar (Sideloadly la firma con tu Apple ID)"
ls "$APP"/*.entitlements >/dev/null 2>&1 && warn "trae entitlements" || ok "sin permisos especiales (entitlements): firma con cuenta gratis"
[ -f "$APP/Assets.car" ] && ok "Assets.car presente" || bad "falta Assets.car (íconos)"
ICONS=$(P CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles | grep -c AppIcon)
[ "$ICONS" -ge 1 ] && ok "ícono de iPhone registrado" || bad "falta el ícono de iPhone en Info.plist"
P "CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconFiles" | grep -q AppIcon && ok "ícono de iPad registrado" || bad "falta el ícono de iPad"
for s in 120 152 167; do xcrun --sdk iphoneos assetutil --info "$APP/Assets.car" 2>/dev/null | grep -q "\"PixelWidth\" : $s" && ok "ícono de ${s}px" || warn "no vi el ícono de ${s}px"; done
[ -n "$(P UILaunchStoryboardName)" ] && [ -d "$APP/$(P UILaunchStoryboardName).storyboardc" ] && ok "pantalla de arranque" || bad "falta la pantalla de arranque"
P UIBackgroundModes | grep -q audio && ok "sigue sonando en segundo plano (modo audio)" || warn "sin modo audio en segundo plano"
for k in $(/usr/libexec/PlistBuddy -c Print "$APP/Info.plist" | grep -oE "NS[A-Za-z]+UsageDescription"); do ok "texto de permiso: $k"; done
[ -d "$APP/Frameworks" ] && echo "Frameworks incluidos: $(ls "$APP/Frameworks" | tr '\n' ' ')" >> $OUT
SIZE=$(du -sh "$APP" | cut -f1); echo "Tamaño de la app: $SIZE" >> $OUT
cat $OUT
MSG=$(sed 's/%/%25/g' $OUT | awk '{printf "%s%%0A", $0}')
if [ $FAIL = 1 ]; then echo "::error title=Auditoría del .ipa::$MSG"; else echo "::notice title=Auditoría del .ipa::$MSG"; fi
exit $FAIL
