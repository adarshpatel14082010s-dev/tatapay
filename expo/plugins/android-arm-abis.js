const { withGradleProperties } = require("expo/config-plugins");

const KEY = "reactNativeArchitectures";
const VALUE = "armeabi-v7a,arm64-v8a";

module.exports = function withAndroidArmAbis(config) {
  return withGradleProperties(config, (config) => {
    const property = config.modResults.find(
      (item) => item.type === "property" && item.key === KEY,
    );
    if (property) {
      property.value = VALUE;
    } else {
      config.modResults.push({ type: "property", key: KEY, value: VALUE });
    }
    return config;
  });
};
