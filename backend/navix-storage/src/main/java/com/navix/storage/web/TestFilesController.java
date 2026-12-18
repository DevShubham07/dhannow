package com.navix.storage.web;

import com.navix.storage.service.LocalDiskStorageService;
import java.io.IOException;
import java.io.InputStream;
import lombok.RequiredArgsConstructor;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * Where {@link LocalDiskStorageService}'s "presigned" URLs point: the test server's stand-in for S3. No
 * session, like S3: the signature on the URL is the permission.
 */
@RestController
@RequiredArgsConstructor
@ConditionalOnProperty("NAVIX_STORAGE_LOCAL_DIR")
public class TestFilesController {

    private final LocalDiskStorageService storage;

    @PutMapping("/api/test-files/{*key}")
    public ResponseEntity<Void> put(@PathVariable String key, @RequestParam long exp, @RequestParam String sig,
                                    @RequestHeader(value = "Content-Type", required = false) String contentType,
                                    InputStream body) throws IOException {
        String k = key.substring(1);
        if (!storage.allowed("PUT", k, exp, sig)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).build();
        }
        byte[] bytes = body.readNBytes(LocalDiskStorageService.MAX_BYTES + 1);
        if (bytes.length > LocalDiskStorageService.MAX_BYTES) {
            return ResponseEntity.status(HttpStatus.PAYLOAD_TOO_LARGE).build();
        }
        storage.store(k, bytes, contentType);
        return ResponseEntity.ok().build();
    }

    @GetMapping("/api/test-files/{*key}")
    public ResponseEntity<byte[]> get(@PathVariable String key, @RequestParam long exp, @RequestParam String sig) {
        String k = key.substring(1);
        if (!storage.allowed("GET", k, exp, sig)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).build();
        }
        return storage.head(k)
                .map(info -> ResponseEntity.ok()
                        // Uploads share the site's origin, so only images and PDFs render; the rest download.
                        .header("Content-Type", safe(info.contentType()))
                        .header("X-Content-Type-Options", "nosniff")
                        .body(storage.fetch(k)))
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    private static String safe(String type) {
        boolean renders = "application/pdf".equals(type) || "image/jpeg".equals(type) || "image/png".equals(type);
        return renders ? type : "application/octet-stream";
    }
}
