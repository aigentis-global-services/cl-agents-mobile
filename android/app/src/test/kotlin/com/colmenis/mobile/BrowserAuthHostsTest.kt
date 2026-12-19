package com.colmenis.mobile

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class BrowserAuthHostsTest {
    private val login = "/api/goose/v1/auth/login"

    @Test fun productionAllowsOnlyTheProductionBuilderlabHost() {
        assertTrue(BrowserAuthHosts.allowsLogin("https://builderlab.colmenis.ai$login", false))
        assertTrue(BrowserAuthHosts.allowsLogin("https://builderlab.colmenis.ai$login?type=cli", false))
        assertTrue(BrowserAuthHosts.allowsLogin("https://BUILDERLAB.colmenis.ai$login", false))
        assertFalse(BrowserAuthHosts.allowsLogin("https://builderlab.dev.colmenis.ai$login", false))
        assertFalse(BrowserAuthHosts.allowsLogin("https://builderlab.colmenis.localhost$login", false))
    }

    @Test fun nonProductionAddsDevAndLocalHosts() {
        assertTrue(BrowserAuthHosts.allowsLogin("https://builderlab.colmenis.ai$login", true))
        assertTrue(BrowserAuthHosts.allowsLogin("https://builderlab.dev.colmenis.ai$login", true))
        assertTrue(BrowserAuthHosts.allowsLogin("https://builderlab.colmenis.localhost$login", true))
    }

    @Test fun refusesEverythingElseInBothModes() {
        val refused = listOf(
            "http://builderlab.colmenis.ai$login",
            "https://colmenis.ai$login",
            "https://sso.colmenis.ai$login",
            "https://evilbuilderlab.colmenis.ai$login",
            "https://builderlab.colmenis.ai.example.com$login",
            "https://a.builderlab.colmenis.ai$login",
            "https://builderlab.colmenis.ai/api/goose/v1/auth/me",
            "https://builderlab.colmenis.ai/auth/native",
            "https://builderlab.colmenis.ai$login/",
            "https://builderlab.colmenis.ai:8443$login",
            "https://user@builderlab.colmenis.ai$login",
            "https://user:pw@builderlab.colmenis.ai$login",
            "https://builderlab.colmenis.ai$login#fragment",
            "https://attacker.example/api/goose/v1/auth/login",
            "https://app.builderlab.xyz/auth/native",
            "https://builderlab.colmenis.ai@attacker.example$login",
            "com.colmenis.mobile:/auth/callback",
            "not a url",
            "",
        )
        for (url in refused) {
            assertFalse(BrowserAuthHosts.allowsLogin(url, false), url)
            assertFalse(BrowserAuthHosts.allowsLogin(url, true), url)
        }
    }
}
