const { withAppBuildGradle } = require('expo/config-plugins');

// Windows allows 260 characters per path, and the C++ build of the app goes beyond that inside a project folder
// like ours. CMake replaces the long part of a file name with a short code once it passes the limit set here.
const setting = `
        if (org.gradle.internal.os.OperatingSystem.current().isWindows()) {
            externalNativeBuild.cmake.arguments "-DCMAKE_OBJECT_PATH_MAX=250"
        }`;

module.exports = (config) =>
  withAppBuildGradle(config, (gradle) => {
    const { contents } = gradle.modResults;
    if (contents.includes('CMAKE_OBJECT_PATH_MAX')) return gradle;
    if (!contents.includes('defaultConfig {')) throw new Error('withShortNativePaths: "defaultConfig" was not found');
    gradle.modResults.contents = contents.replace('defaultConfig {', `defaultConfig {${setting}`);
    return gradle;
  });
