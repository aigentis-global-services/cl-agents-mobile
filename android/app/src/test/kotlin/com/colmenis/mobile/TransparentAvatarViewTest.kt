package com.colmenis.mobile

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TransparentAvatarViewTest {
    @Test
    fun `only bundled HTTPS WebM URLs may enter the local document`() {
        val url = "https://assets.colmenis.ai/avatars/20260925T154625166Z/webm/gloopies/gloopies-13.webm"
        assertTrue(isTransparentAvatarVideo(url))
        listOf(
            url.replace("https:", "http:"),
            url.replace(".ai/", ".ai.evil.example/"),
            url.replace("assets.colmenis.ai", "assetsXcolmenis.ai"),
            url.replace("assets.colmenis.ai", "dwwgwmfqqjotj.cloudfront.net"),
            url.replace("/avatars/", "/other/"),
            url.replace("gloopies-13", "../gloopies-13"),
            "$url?redirect=https://evil.example",
            "$url#fragment",
            url.replace("gloopies-13", "\"><script>"),
            "file:///avatar.webm",
        ).forEach { assertFalse(it, isTransparentAvatarVideo(it)) }
    }
}
