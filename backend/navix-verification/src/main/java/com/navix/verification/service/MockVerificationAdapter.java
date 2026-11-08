package com.navix.verification.service;

import com.navix.common.verification.VerificationPort;
import java.util.List;
import java.util.UUID;

/**
 * Stand-in for every identity, bureau and bank check on the test server
 * ({@code NAVIX_VERIFICATION_CHAIN=mock}, see {@code scripts/run-demo.ps1}). It calls nobody and answers
 * for one made-up person, so the name checks agree across PAN, Aadhaar and bank.
 * {@code ProductionConfigGuard} refuses it under {@code NAVIX_ENV=prod}.
 *
 * <p>The answers carry no masked Aadhaar and the Aadhaar answer no date of birth: the fraud rules compare
 * those with what the borrower typed, and a tester types anything.
 */
class MockVerificationAdapter implements VerificationPort {

    static final String PROVIDER = "MOCK";

    private static final String NAME = "Test Borrower";
    private static final String DOB = "1995-01-15";

    private final String handoffUrl;

    /** @param handoffUrl the page the app opens where a real provider would show its own */
    MockVerificationAdapter(String handoffUrl) {
        this.handoffUrl = handoffUrl;
    }

    private static String txn() {
        return "mock-" + UUID.randomUUID();
    }

    @Override
    public PanCheck verifyPan(String pan, String clientRef) {
        return new PanCheck(txn(), PROVIDER, true, NAME, DOB, "M", true, null, pan, "Haryana", "122001",
                "VALID", null, true, "NO");
    }

    @Override
    public PanAadhaarLinkCheck verifyPanAadhaarLink(String pan, String aadhaar, String clientRef) {
        return new PanAadhaarLinkCheck(PROVIDER, true, null, "Linked", "LINKED");
    }

    @Override
    public EmailCheck verifyEmail(String email, String individualName, String establishmentName, String clientRef) {
        return new EmailCheck(txn(), PROVIDER, true, true, true, false, establishmentName, "VALID",
                email.substring(email.indexOf('@') + 1), true, null, null, null, individualName, establishmentName, 1.0);
    }

    @Override
    public AddressCheck verifyAddress(double latitude, double longitude, String clientRef) {
        return new AddressCheck(txn(), PROVIDER, true, "Test address, Gurugram", "122001", "Haryana", "Gurugram",
                "India", 1.0);
    }

    @Override
    public BureauCheck pullBureau(String pan, String name, String mobile, String dob, String otp, String clientRef) {
        return new BureauCheck(txn(), PROVIDER, 750, false, 1, 0, 0.0, null);
    }

    @Override
    public PennyDropCheck pennyDrop(String accountNumber, String ifsc, String clientRef) {
        return new PennyDropCheck(txn(), PROVIDER, true, NAME, "Test Bank", ifsc, "TEST-RRN", null, "true");
    }

    @Override
    public EmploymentCheck verifyEmployment(String pan, String mobile, String dob, String employeeName,
                                            String employerName, String uan, String clientRef) {
        return new EmploymentCheck(txn(), PROVIDER, true, false, null, true, "100000000000", 1, employerName,
                "TEST", "TEST", "2022-01-01", null, false, null, "TEST", true, true, 1.0, true, true, NAME, DOB, "M");
    }

    @Override
    public FaceLivenessCheck faceLiveness(String imageUrl, String referenceImageUrl, String clientRef) {
        return new FaceLivenessCheck(txn(), PROVIDER, true, 1.0, false, false);
    }

    @Override
    public LivenessSession livenessInit(String matchImageUrl, String clientRef) {
        return new LivenessSession(txn(), PROVIDER, "mock", handoffUrl);
    }

    @Override
    public LivenessResultCheck livenessResult(String token) {
        return new LivenessResultCheck(txn(), PROVIDER, true, true, 1.0, null, null, null, true);
    }

    @Override
    public DigiLockerSession digilockerInit(String redirectUrl, int expiryMinutes, boolean signupFlow) {
        return new DigiLockerSession(txn(), "mock-" + UUID.randomUUID(), handoffUrl, expiryMinutes * 60);
    }

    @Override
    public DigiLockerStatus digilockerStatus(String clientId) {
        return new DigiLockerStatus(txn(), "completed", true, false, true);
    }

    @Override
    public List<DigiLockerDoc> digilockerList(String clientId) {
        return List.of();
    }

    @Override
    public DigiLockerDownload digilockerDownload(String clientId, String fileId) {
        return new DigiLockerDownload(txn(), null, null);
    }

    @Override
    public AadhaarResult digilockerAadhaar(String clientId) {
        return new AadhaarResult(txn(), NAME, null, "M", null, "Test address, Gurugram, Haryana 122001", "Haryana",
                "Gurugram", "Gurugram", "122001", "India", "Test address", null, null, null, null, null, null, true);
    }
}
