#!/usr/bin/env bash
set -euo pipefail

# WireGuard Android AAR Rebuild Script with 16KB Page Size Support
# This script clones the latest WireGuard Android source, applies patches for 16KB alignment,
# and builds a new AAR that supports Android 15+ devices with 16KB page sizes.

echo "🔧 WireGuard Android AAR Rebuild Script"
echo "========================================"

# Auto-detect Android Studio installations
AUTO_DETECT_PATHS() {
    # Java from Android Studio
    if [[ -d "/Applications/Android Studio.app/Contents/jbr" ]]; then
        export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
        echo "✅ Auto-detected Java: $JAVA_HOME"
    fi

    # Android SDK from default location
    if [[ -d "$HOME/Library/Android/sdk" ]]; then
        export ANDROID_HOME="$HOME/Library/Android/sdk"
        echo "✅ Auto-detected Android SDK: $ANDROID_HOME"
    fi

    # NDK from SDK
    if [[ -d "$ANDROID_HOME/ndk" ]]; then
        NDK_VERSION=$(ls "$ANDROID_HOME/ndk" | head -1)
        export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$NDK_VERSION"
        echo "✅ Auto-detected NDK: $ANDROID_NDK_HOME (version: $NDK_VERSION)"
    fi
}

# Run auto-detection
AUTO_DETECT_PATHS

# Ensure JAVA_HOME is exported for all commands
export JAVA_HOME

# Check prerequisites
check_prerequisites() {
    echo "📋 Checking prerequisites..."

    # Check Java (17+ is supported, 21 is fine)
    JAVA_VERSION=$(java -version 2>&1 | head -1 | cut -d'"' -f2 | cut -d'.' -f1)
    if [[ "$JAVA_VERSION" -lt 17 ]]; then
        echo "❌ Java 17+ is required. Found Java $JAVA_VERSION"
        echo "   Current JAVA_HOME: $JAVA_HOME"
        exit 1
    else
        echo "✅ Java $JAVA_VERSION detected (compatible)"
    fi

    # Check Android SDK
    if [[ -z "${ANDROID_HOME:-}" ]]; then
        echo "❌ ANDROID_HOME is not set"
        echo "   On macOS: export ANDROID_HOME=\$HOME/Library/Android/sdk"
        exit 1
    fi

    # Check NDK
    if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
        echo "❌ ANDROID_NDK_HOME is not set"
        echo "   Set to: export ANDROID_NDK_HOME=\$ANDROID_HOME/ndk/<version>"
        exit 1
    fi

    # Check NDK version
    NDK_VERSION_NUM=$(basename "$ANDROID_NDK_HOME" | cut -d'.' -f1)
    if [[ "$NDK_VERSION_NUM" -lt 28 ]]; then
        echo "⚠️  NDK r28+ is recommended for 16KB page size support (found r$NDK_VERSION_NUM)"
    else
        echo "✅ NDK r$NDK_VERSION_NUM detected (compatible)"
    fi

    echo "✅ Prerequisites check passed"
}

# Cleanup and clone
clone_repository() {
    echo "📥 Cloning WireGuard Android repository..."

# --- Clone or reuse existing source ---
    if [[ ! -d "wireguard-android" ]]; then
    git clone --recurse-submodules https://git.zx2c4.com/wireguard-android
    else
    echo "Using existing wireguard-android directory..."
    fi
    cd wireguard-android


    # Set up local.properties
    printf "sdk.dir=%s\n" "${ANDROID_HOME}" > local.properties
    echo "✅ Repository cloned and configured"
}

# Apply macOS-specific patches
apply_macos_patches() {
    if [[ "$(uname)" == "Darwin" ]]; then
        echo "🍎 Applying macOS-specific patches..."

        MAKEFILE="tunnel/tools/libwg-go/Makefile"
        if [[ -f "$MAKEFILE" ]]; then
            echo "  - Patching libwg-go Makefile for macOS..."
            sed -i.bak \
                -e "s/flock \"\\\$@.lock\" -c ' \\\\/ /g" \
                -e "s/mv \"\\\$@.tmp\" \"\\\$@\"'/mv \"\\\$@.tmp\" \"\\\$@\"/g" \
                -e "s/touch \"\\\$@\"'/touch \"\\\$@\"/g" \
                -e 's/sha256sum -c/shasum -a 256 -c/g' \
                "$MAKEFILE"
        fi
        echo "✅ macOS patches applied"
    fi
}

# Apply 16KB page size patches
apply_page_size_patches() {
    echo "🔧 Applying 16KB page size patches..."

    # Patch Gradle configuration for flexible page sizes and Java 11 compatibility
    GRADLE_KTS="tunnel/build.gradle.kts"
    if [[ -f "$GRADLE_KTS" && ! $(grep -F ANDROID_MAX_PAGE_SIZE "$GRADLE_KTS") ]]; then
        echo "  - Enabling flexible/16KB page size in Gradle config..."
        /usr/bin/sed -i.bak $'/arguments\\(.*\\)/a \\\narguments("-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON")\\\narguments("-DANDROID_MAX_PAGE_SIZE=16384")' "$GRADLE_KTS"
    else
        echo "  - Gradle config already has page size settings"
    fi

    # Use Java 11 instead of Java 8 to support modern features while maintaining broad compatibility
    if [[ -f "$GRADLE_KTS" ]]; then
        echo "  - Setting Java 11 compatibility..."
        # Replace any existing Java version settings with Java 11
        /usr/bin/sed -i.bak 's/sourceCompatibility = JavaVersion.VERSION_[0-9_]*/sourceCompatibility = JavaVersion.VERSION_11/g' "$GRADLE_KTS"
        /usr/bin/sed -i.bak 's/targetCompatibility = JavaVersion.VERSION_[0-9_]*/targetCompatibility = JavaVersion.VERSION_11/g' "$GRADLE_KTS"

        # Add Java 11 compatibility if not present
        if ! grep -q "sourceCompatibility.*JavaVersion.VERSION_11" "$GRADLE_KTS"; then
            /usr/bin/sed -i.bak $'/compileOptions {/a \\\n        sourceCompatibility = JavaVersion.VERSION_11\\\n        targetCompatibility = JavaVersion.VERSION_11' "$GRADLE_KTS"
        fi

        echo "  - Java 11 compatibility configured"
    fi

    # Fix Java Record in Statistics.java to be compatible with older Android versions
    STATS_FILE="tunnel/src/main/java/com/wireguard/android/backend/Statistics.java"
    if [[ -f "$STATS_FILE" ]]; then
        if grep -q "public record PeerStats" "$STATS_FILE"; then
            echo "  - Converting Java Record to standard class for compatibility..."

            # Backup the file
            cp "$STATS_FILE" "$STATS_FILE.backup"

            # Use awk for reliable multi-line replacement
            awk '
            /public record PeerStats/ {
                print "    public static final class PeerStats {"
                print "        private final long rxBytes;"
                print "        private final long txBytes;"
                print "        private final long latestHandshakeEpochMillis;"
                print ""
                print "        public PeerStats(long rxBytes, long txBytes, long latestHandshakeEpochMillis) {"
                print "            this.rxBytes = rxBytes;"
                print "            this.txBytes = txBytes;"
                print "            this.latestHandshakeEpochMillis = latestHandshakeEpochMillis;"
                print "        }"
                print ""
                print "        public long rxBytes() {"
                print "            return rxBytes;"
                print "        }"
                print ""
                print "        public long txBytes() {"
                print "            return txBytes;"
                print "        }"
                print ""
                print "        public long latestHandshakeEpochMillis() {"
                print "            return latestHandshakeEpochMillis;"
                print "        }"
                print ""
                print "        @Override"
                print "        public boolean equals(Object obj) {"
                print "            if (obj == this) return true;"
                print "            if (obj == null || obj.getClass() != this.getClass()) return false;"
                print "            PeerStats that = (PeerStats) obj;"
                print "            return this.rxBytes == that.rxBytes &&"
                print "                   this.txBytes == that.txBytes &&"
                print "                   this.latestHandshakeEpochMillis == that.latestHandshakeEpochMillis;"
                print "        }"
                print ""
                print "        @Override"
                print "        public int hashCode() {"
                print "            return java.util.Objects.hash(rxBytes, txBytes, latestHandshakeEpochMillis);"
                print "        }"
                print ""
                print "        @Override"
                print "        public String toString() {"
                print "            return \"PeerStats[\" +"
                print "                   \"rxBytes=\" + rxBytes + \", \" +"
                print "                   \"txBytes=\" + txBytes + \", \" +"
                print "                   \"latestHandshakeEpochMillis=\" + latestHandshakeEpochMillis + '\'']'\'';"
                print "        }"
                print "    }"
                next
            }
            { print }
            ' "$STATS_FILE" > "$STATS_FILE.tmp"

            mv "$STATS_FILE.tmp" "$STATS_FILE"

            if grep -q "public static final class PeerStats" "$STATS_FILE"; then
                echo "  - ✅ Java Record converted successfully"
                rm -f "$STATS_FILE.backup"
            else
                echo "  - ❌ Failed to convert Java Record, restoring backup"
                mv "$STATS_FILE.backup" "$STATS_FILE"
                exit 1
            fi
        else
            echo "  - Statistics.java already using standard class (no record found)"
        fi
    else
        echo "  - ⚠️  Statistics.java not found at expected location"
    fi

    # Patch CMakeLists.txt for linker flags
    CMAKE_FILE="tunnel/tools/CMakeLists.txt"
    if [[ -f "$CMAKE_FILE" && ! $(grep -F 'max-page-size' "$CMAKE_FILE") ]]; then
        echo "  - Patching CMakeLists.txt to link with 16KB page size..."
        /usr/bin/sed -i.bak $'/project\\("WireGuard"\\)/a \\\nset(_REQ_LINK_FLAGS "-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384")\\\nadd_link_options(${_REQ_LINK_FLAGS})\\\nset(CMAKE_EXE_LINKER_FLAGS     "${CMAKE_EXE_LINKER_FLAGS} ${_REQ_LINK_FLAGS}")\\\nset(CMAKE_SHARED_LINKER_FLAGS  "${CMAKE_SHARED_LINKER_FLAGS} ${_REQ_LINK_FLAGS}")\\\nset(CMAKE_MODULE_LINKER_FLAGS  "${CMAKE_MODULE_LINKER_FLAGS} ${_REQ_LINK_FLAGS}")' "$CMAKE_FILE"
    else
        echo "  - CMakeLists.txt already has linker flags"
    fi

    echo "✅ Page size patches applied"
}

# Build and publish
build_and_publish() {
    echo "🔨 Building and publishing AAR..."

    # Set JAVA_HOME for Gradle
    export JAVA_HOME

    # Build debug AAR (no signing required) with Java 11 compatibility
    if ./gradlew --no-daemon :tunnel:assembleDebug; then
        echo "✅ Debug build successful"
    else
        echo "❌ Build failed. Check the logs above for errors."
        exit 1
    fi

    # Manually publish to Maven Local (avoid GPG signing)
    echo "📦 Publishing AAR to Maven Local..."
    AAR_FILE="tunnel/build/outputs/aar/tunnel-debug.aar"
    if [[ -f "$AAR_FILE" ]]; then
        # Create Maven Local directory structure
        MAVEN_LOCAL="$HOME/.m2/repository/com/wireguard/android/tunnel"
        VERSION="1.0.$(date +%Y%m%d)-debug"
        VERSION_DIR="$MAVEN_LOCAL/$VERSION"

        mkdir -p "$VERSION_DIR"

        # Copy AAR and create POM
        cp "$AAR_FILE" "$VERSION_DIR/tunnel-$VERSION.aar"

        # Create a simple POM file
        cat > "$VERSION_DIR/tunnel-$VERSION.pom" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 http://maven.apache.org/xsd/maven-4.0.0.xsd">
    <modelVersion>4.0.0</modelVersion>
    <groupId>com.wireguard.android</groupId>
    <artifactId>tunnel</artifactId>
    <version>$VERSION</version>
    <packaging>aar</packaging>
    <name>WireGuard Tunnel</name>
    <description>WireGuard VPN tunnel library with 16KB page size support</description>
</project>
EOF

        echo "✅ AAR published to Maven Local"
        echo "   Version: $VERSION"
        echo "   Location: $VERSION_DIR"
    else
        echo "❌ AAR file not found: $AAR_FILE"
        exit 1
    fi

    # Find the published version
    LOCAL_REPO="$HOME/.m2/repository/com/wireguard/android/tunnel"
    if [[ -d "$LOCAL_REPO" ]]; then
        VERSION=$(ls "$LOCAL_REPO" | grep -v maven-metadata | head -1)
        echo "📦 AAR published to Maven Local"
        echo "   Version: $VERSION"
        echo "   Location: $LOCAL_REPO/$VERSION"
    fi
}

# Main execution
main() {
    check_prerequisites
    clone_repository
    apply_macos_patches
    apply_page_size_patches
    build_and_publish

    echo ""
    echo "🎉 WireGuard AAR rebuild completed successfully!"
    echo ""
    echo "Next steps:"
    echo "1. Update your Flutter project's Gradle files (see gradle_configs/)"
    echo "2. Run 'flutter clean && flutter build apk --release'"
    echo "3. Verify 16KB alignment with verification script"
}

# Run main function
main "$@"