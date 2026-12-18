package com.navix.storage.service;

import com.navix.common.storage.DocumentStoragePort.ObjectInfo;
import com.navix.storage.config.StorageProperties;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Optional;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Primary;
import org.springframework.stereotype.Service;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;

/**
 * Test server only ({@code scripts/run-demo.ps1}): documents on this disk instead of S3, with "presigned"
 * URLs that {@code TestFilesController} serves under the same HMAC-and-expiry rules. Switched on by
 * {@code NAVIX_STORAGE_LOCAL_DIR}; {@code ProductionConfigGuard} refuses that under {@code NAVIX_ENV=prod}.
 *
 * <p>ponytail: no encryption at rest and no per-user quota, because only made-up data belongs on it. Real
 * documents need the S3 stack.
 */
@Service
@Primary
@ConditionalOnProperty("NAVIX_STORAGE_LOCAL_DIR")
public class LocalDiskStorageService extends DocumentStorageService {

    /** As the remote-document cap in {@link DocumentStorageService}. */
    public static final int MAX_BYTES = 10 * 1024 * 1024;

    private final Path root;
    private final String baseUrl;
    private final byte[] secret;
    private final long ttlSeconds;

    public LocalDiskStorageService(S3Client s3Client, S3Presigner s3Presigner, StorageProperties props,
                                   @Value("${NAVIX_STORAGE_LOCAL_DIR}") String dir,
                                   @Value("${NAVIX_STORAGE_LOCAL_BASE_URL}") String baseUrl,
                                   @Value("${navix.auth.secret}") String secret) {
        super(s3Client, s3Presigner, props);
        this.root = Path.of(dir).toAbsolutePath().normalize();
        this.baseUrl = baseUrl;
        this.secret = secret.getBytes(StandardCharsets.UTF_8);
        this.ttlSeconds = props.presignTtlSeconds() > 0 ? props.presignTtlSeconds() : 900;
    }

    @Override
    public String presignUpload(String key, String contentType) {
        return url("PUT", key, Duration.ofSeconds(ttlSeconds));
    }

    @Override
    public String presignDownload(String key, Duration ttl) {
        return url("GET", key, ttl);
    }

    private String url(String method, String key, Duration ttl) {
        long exp = Instant.now().plus(ttl).getEpochSecond();
        return baseUrl + "/api/test-files/" + key + "?exp=" + exp + "&sig=" + sign(method, key, exp);
    }

    /** Is this URL one {@link #url} issued, for this method and key, and not expired? */
    public boolean allowed(String method, String key, long exp, String sig) {
        return Instant.now().getEpochSecond() <= exp
                && MessageDigest.isEqual(sign(method, key, exp).getBytes(StandardCharsets.UTF_8),
                        sig.getBytes(StandardCharsets.UTF_8));
    }

    private String sign(String method, String key, long exp) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(secret, "HmacSHA256"));
            byte[] tag = mac.doFinal((method + "\n" + key + "\n" + exp).getBytes(StandardCharsets.UTF_8));
            return Base64.getUrlEncoder().withoutPadding().encodeToString(tag);
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    }

    private Path path(String key) {
        Path p = root.resolve(key).normalize();
        if (!p.startsWith(root) || p.equals(root)) {
            throw new IllegalArgumentException("bad storage key");
        }
        return p;
    }

    private Path typeOf(Path file) {
        return file.resolveSibling(file.getFileName() + ".type");
    }

    @Override
    public void store(String key, byte[] content, String contentType) {
        Path p = path(key);
        try {
            Files.createDirectories(p.getParent());
            Files.write(p, content);
            Files.writeString(typeOf(p), contentType == null ? "application/octet-stream" : contentType);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    @Override
    public byte[] fetch(String key) {
        try {
            return Files.readAllBytes(path(key));
        } catch (IOException e) {
            throw new IllegalStateException("object not found: " + key, e);
        }
    }

    @Override
    public void delete(String key) {
        Path p = path(key);
        try {
            Files.deleteIfExists(p);
            Files.deleteIfExists(typeOf(p));
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    @Override
    public boolean exists(String key) {
        return Files.isRegularFile(path(key));
    }

    @Override
    public Optional<ObjectInfo> head(String key) {
        Path p = path(key);
        if (!Files.isRegularFile(p)) {
            return Optional.empty();
        }
        try {
            return Optional.of(new ObjectInfo(Files.size(p), Files.readString(typeOf(p))));
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }
}
