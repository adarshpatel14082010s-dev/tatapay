import Constants from "expo-constants";
import { useRef, useState } from "react";
import { ActivityIndicator, View } from "react-native";
import { WebView } from "react-native-webview";
import type { WebViewNavigation } from "react-native-webview";

export default function HomeScreen() {
  const webViewRef = useRef<WebView>(null);
  const initialLoadComplete = useRef(false);
  const [loading, setLoading] = useState(true);
  const fallbackUrl = "https://zesty-raindrop-bf40e8.netlify.app/auth";
  const appUrl =
    Constants.expoConfig?.extra?.tatapayUrl?.toString().replace(/\/+$/, "") ?? fallbackUrl;

  return (
    <View className="flex-1 bg-[#f3f6fc]">
      <WebView
        ref={webViewRef}
        source={{ uri: appUrl }}
        originWhitelist={["https://*"]}
        sharedCookiesEnabled
        javaScriptEnabled
        domStorageEnabled
        mediaPlaybackRequiresUserAction={false}
        allowsInlineMediaPlayback
        onLoadStart={() => {
          if (!initialLoadComplete.current) setLoading(true);
        }}
        onLoadEnd={() => {
          initialLoadComplete.current = true;
          setLoading(false);
        }}
        onError={() => {
          initialLoadComplete.current = true;
          setLoading(false);
        }}
        onHttpError={() => {
          initialLoadComplete.current = true;
          setLoading(false);
        }}
        onShouldStartLoadWithRequest={(request: WebViewNavigation) =>
          /^https:\/\//.test(request.url)
        }
        onContentProcessDidTerminate={() => webViewRef.current?.reload()}
      />
      {loading && (
        <View className="absolute inset-0 items-center justify-center bg-[#f3f6fc]">
          <ActivityIndicator size="large" color="#16a34a" />
        </View>
      )}
    </View>
  );
}
