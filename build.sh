#!/bin/bash
# Builds Vela (Release). The two settings at the end give the sandboxed app
# network access and permission to open files you choose.
cd "$(dirname "$0")" || exit 1
xcodebuild -scheme Vela -configuration Release -destination 'platform=macOS' -derivedDataPath ./build \
  MACOSX_DEPLOYMENT_TARGET=26.0 ENABLE_OUTGOING_NETWORK_CONNECTIONS=YES ENABLE_USER_SELECTED_FILES=readonly build
echo ""
echo "Built: $(pwd)/build/Build/Products/Release/Vela.app"
echo "Copy it to Applications with: cp -R build/Build/Products/Release/Vela.app /Applications/"
