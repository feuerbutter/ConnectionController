import NetworkExtension

public enum RouterProfile {
    public static func belongsToManager(_ proxy: NETransparentProxyManager) -> Bool {
        (proxy.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == AppRoutingPolicy.extensionIdentifier
    }

    @discardableResult
    public static func removeOnDemandStart(from proxy: NETransparentProxyManager) -> Bool {
        guard belongsToManager(proxy), proxy.isOnDemandEnabled || !(proxy.onDemandRules ?? []).isEmpty else { return false }
        proxy.isOnDemandEnabled = false
        proxy.onDemandRules = nil
        return true
    }
}
