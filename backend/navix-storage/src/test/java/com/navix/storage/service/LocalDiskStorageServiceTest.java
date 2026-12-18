package com.navix.storage.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.navix.storage.config.StorageProperties;
import java.net.URI;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class LocalDiskStorageServiceTest {

    @TempDir
    Path dir;

    private LocalDiskStorageService storage() {
        return new LocalDiskStorageService(null, null, new StorageProperties("b", 900, null), dir.toString(),
                "https://test.example", "secret");
    }

    @Test
    void storesReadsAndDeletes() {
        var s = storage();
        s.store("applications/1/selfie/1.jpg", new byte[] {1, 2}, "image/jpeg");

        assertThat(s.exists("applications/1/selfie/1.jpg")).isTrue();
        assertThat(s.fetch("applications/1/selfie/1.jpg")).containsExactly(1, 2);
        assertThat(s.head("applications/1/selfie/1.jpg").orElseThrow().contentType()).isEqualTo("image/jpeg");

        s.delete("applications/1/selfie/1.jpg");
        assertThat(s.exists("applications/1/selfie/1.jpg")).isFalse();
        assertThat(s.head("applications/1/selfie/1.jpg")).isEmpty();
    }

    @Test
    void aUrlIsGoodOnlyForItsMethodAndKeyAndUntilItExpires() {
        var s = storage();
        URI put = URI.create(s.presignUpload("a/b.jpg", "image/jpeg"));
        assertThat(put.getPath()).isEqualTo("/api/test-files/a/b.jpg");
        long exp = Long.parseLong(put.getQuery().split("&")[0].substring(4));
        String sig = put.getQuery().split("&sig=")[1];

        assertThat(s.allowed("PUT", "a/b.jpg", exp, sig)).isTrue();
        assertThat(s.allowed("GET", "a/b.jpg", exp, sig)).isFalse();
        assertThat(s.allowed("PUT", "a/c.jpg", exp, sig)).isFalse();
        assertThat(s.allowed("PUT", "a/b.jpg", exp + 1, sig)).isFalse();

        URI old = URI.create(s.presignDownload("a/b.jpg", Duration.ofSeconds(-1)));
        long past = Long.parseLong(old.getQuery().split("&")[0].substring(4));
        assertThat(past).isLessThan(Instant.now().getEpochSecond());
        assertThat(s.allowed("GET", "a/b.jpg", past, old.getQuery().split("&sig=")[1])).isFalse();
    }

    @Test
    void aKeyCannotLeaveTheFolder() {
        var s = storage();
        assertThatThrownBy(() -> s.store("../outside.txt", new byte[] {1}, "text/plain"))
                .isInstanceOf(IllegalArgumentException.class);
    }
}
