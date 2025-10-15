;; SafeFood Certificate Registry Contract
;; Manages food safety certificates, issuance, and verification

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_CERTIFICATE_NOT_FOUND (err u201))
(define-constant ERR_CERTIFICATE_EXISTS (err u202))
(define-constant ERR_CERTIFICATE_EXPIRED (err u203))
(define-constant ERR_INVALID_CERTIFICATE_TYPE (err u204))
(define-constant ERR_INVALID_INPUT (err u205))
(define-constant ERR_INSPECTOR_NOT_AUTHORIZED (err u206))
(define-constant ERR_BUSINESS_NOT_FOUND (err u207))
(define-constant ERR_INVALID_EXPIRATION (err u208))

;; Certificate types
(define-constant CERT_TYPE_HACCP u1)
(define-constant CERT_TYPE_ORGANIC u2)
(define-constant CERT_TYPE_HALAL u3)
(define-constant CERT_TYPE_KOSHER u4)
(define-constant CERT_TYPE_FDA_APPROVED u5)
(define-constant CERT_TYPE_LOCAL_HEALTH u6)

;; Certificate status
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_EXPIRED u2)
(define-constant STATUS_REVOKED u3)

;; Minimum blocks for certificate validity (approximately 1 month)
(define-constant MIN_CERTIFICATE_DURATION u4320)

;; Data structures

;; Registered businesses
(define-map businesses
    principal
    {
        name: (string-ascii 100),
        business-type: (string-ascii 50),
        address: (string-ascii 200),
        registered-at: uint,
        total-certificates: uint
    }
)

;; Certificates - using a composite key of business + certificate type + issue date
(define-map certificates
    {
        business: principal,
        cert-type: uint,
        issue-block: uint
    }
    {
        certificate-id: (string-ascii 32),
        inspector: principal,
        business-name: (string-ascii 100),
        cert-type: uint,
        issue-date: uint,
        expiration-date: uint,
        status: uint,
        inspection-score: uint,
        notes: (string-ascii 500),
        renewed-from: (optional (string-ascii 32))
    }
)

;; Track certificate IDs for easy lookup
(define-map certificate-lookup (string-ascii 32) {
    business: principal,
    cert-type: uint,
    issue-block: uint
})

;; Track total certificates issued
(define-data-var total-certificates uint u0)

;; Track total businesses registered
(define-data-var total-businesses uint u0)

;; Helper functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (is-valid-cert-type (cert-type uint))
    (and 
        (>= cert-type CERT_TYPE_HACCP) 
        (<= cert-type CERT_TYPE_LOCAL_HEALTH)
    )
)

(define-private (is-string-valid-100 (str (string-ascii 100)))
    (> (len str) u0)
)

(define-private (is-string-valid-200 (str (string-ascii 200)))
    (> (len str) u0)
)

(define-private (generate-certificate-key (business principal) (cert-type uint) (issue-block uint))
    {
        business: business,
        cert-type: cert-type,
        issue-block: issue-block
    }
)

(define-private (is-certificate-active (cert-data (tuple (certificate-id (string-ascii 32)) (inspector principal) (business-name (string-ascii 100)) (cert-type uint) (issue-date uint) (expiration-date uint) (status uint) (inspection-score uint) (notes (string-ascii 500)) (renewed-from (optional (string-ascii 32))))))
    (and 
        (is-eq (get status cert-data) STATUS_ACTIVE)
        (> (get expiration-date cert-data) stacks-block-height)
    )
)

;; Public functions

;; Register a new business
(define-public (register-business 
    (business principal)
    (name (string-ascii 100))
    (business-type (string-ascii 50))
    (address (string-ascii 200))
)
    (begin
        (asserts! (is-string-valid-100 name) ERR_INVALID_INPUT)
        (asserts! (is-string-valid-100 business-type) ERR_INVALID_INPUT)
        (asserts! (is-string-valid-200 address) ERR_INVALID_INPUT)
        (asserts! (is-none (map-get? businesses business)) ERR_CERTIFICATE_EXISTS)
        
        (map-set businesses business {
            name: name,
            business-type: business-type,
            address: address,
            registered-at: stacks-block-height,
            total-certificates: u0
        })
        
        (var-set total-businesses (+ (var-get total-businesses) u1))
        
        (print {
            event: "business-registered",
            business: business,
            name: name,
            business-type: business-type,
            block-height: stacks-block-height
        })
        
        (ok business)
    )
)

;; Issue a new certificate (only authorized inspectors can do this)
(define-public (issue-certificate
    (business principal)
    (cert-type uint)
    (certificate-id (string-ascii 32))
    (expiration-blocks uint)
    (inspection-score uint)
    (notes (string-ascii 500))
)
    (begin
        ;; Validate inputs
        (asserts! (is-valid-cert-type cert-type) ERR_INVALID_CERTIFICATE_TYPE)
        (asserts! (>= expiration-blocks MIN_CERTIFICATE_DURATION) ERR_INVALID_EXPIRATION)
        (asserts! (<= inspection-score u100) ERR_INVALID_INPUT)
        (asserts! (is-string-valid-100 certificate-id) ERR_INVALID_INPUT)
        
        ;; Check if business is registered
        (let ((business-data (unwrap! (map-get? businesses business) ERR_BUSINESS_NOT_FOUND)))
            
            ;; Generate certificate key
            (let ((cert-key (generate-certificate-key business cert-type stacks-block-height))
                  (expiration-date (+ stacks-block-height expiration-blocks)))
                
                ;; Check if certificate already exists for this business/type/block combo
                (asserts! (is-none (map-get? certificates cert-key)) ERR_CERTIFICATE_EXISTS)
                (asserts! (is-none (map-get? certificate-lookup certificate-id)) ERR_CERTIFICATE_EXISTS)
                
                ;; Store certificate
                (map-set certificates cert-key {
                    certificate-id: certificate-id,
                    inspector: tx-sender,
                    business-name: (get name business-data),
                    cert-type: cert-type,
                    issue-date: stacks-block-height,
                    expiration-date: expiration-date,
                    status: STATUS_ACTIVE,
                    inspection-score: inspection-score,
                    notes: notes,
                    renewed-from: none
                })
                
                ;; Store certificate lookup
                (map-set certificate-lookup certificate-id cert-key)
                
                ;; Update business certificate count
                (map-set businesses business 
                    (merge business-data {
                        total-certificates: (+ (get total-certificates business-data) u1)
                    })
                )
                
                ;; Increment total certificates
                (var-set total-certificates (+ (var-get total-certificates) u1))
                
                (print {
                    event: "certificate-issued",
                    business: business,
                    certificate-id: certificate-id,
                    cert-type: cert-type,
                    inspector: tx-sender,
                    expiration-date: expiration-date,
                    inspection-score: inspection-score,
                    block-height: stacks-block-height
                })
                
                (ok certificate-id)
            )
        )
    )
)

;; Renew a certificate before it expires
(define-public (renew-certificate
    (certificate-id (string-ascii 32))
    (new-certificate-id (string-ascii 32))
    (additional-blocks uint)
    (new-inspection-score uint)
    (new-notes (string-ascii 500))
)
    (begin
        (asserts! (>= additional-blocks MIN_CERTIFICATE_DURATION) ERR_INVALID_EXPIRATION)
        (asserts! (<= new-inspection-score u100) ERR_INVALID_INPUT)
        (asserts! (is-string-valid-100 new-certificate-id) ERR_INVALID_INPUT)
        
        ;; Get original certificate
        (let ((cert-key (unwrap! (map-get? certificate-lookup certificate-id) ERR_CERTIFICATE_NOT_FOUND)))
            (let ((cert-data (unwrap! (map-get? certificates cert-key) ERR_CERTIFICATE_NOT_FOUND))
                  (business (get business cert-key))
                  (cert-type (get cert-type cert-key))
                  (business-data (unwrap! (map-get? businesses business) ERR_BUSINESS_NOT_FOUND)))
                
                ;; Verify certificate is still active and not expired
                (asserts! (is-certificate-active cert-data) ERR_CERTIFICATE_EXPIRED)
                
                ;; Create new certificate key
                (let ((new-cert-key (generate-certificate-key business cert-type stacks-block-height))
                      (new-expiration (+ stacks-block-height additional-blocks)))
                    
                    ;; Ensure new certificate ID doesn't exist
                    (asserts! (is-none (map-get? certificate-lookup new-certificate-id)) ERR_CERTIFICATE_EXISTS)
                    
                    ;; Create renewed certificate
                    (map-set certificates new-cert-key {
                        certificate-id: new-certificate-id,
                        inspector: tx-sender,
                        business-name: (get business-name cert-data),
                        cert-type: cert-type,
                        issue-date: stacks-block-height,
                        expiration-date: new-expiration,
                        status: STATUS_ACTIVE,
                        inspection-score: new-inspection-score,
                        notes: new-notes,
                        renewed-from: (some certificate-id)
                    })
                    
                    ;; Store new certificate lookup
                    (map-set certificate-lookup new-certificate-id new-cert-key)
                    
                    ;; Mark old certificate as expired
                    (map-set certificates cert-key 
                        (merge cert-data { status: STATUS_EXPIRED })
                    )
                    
                    ;; Increment total certificates
                    (var-set total-certificates (+ (var-get total-certificates) u1))
                    
                    (print {
                        event: "certificate-renewed",
                        business: business,
                        old-certificate-id: certificate-id,
                        new-certificate-id: new-certificate-id,
                        cert-type: cert-type,
                        inspector: tx-sender,
                        new-expiration: new-expiration,
                        block-height: stacks-block-height
                    })
                    
                    (ok new-certificate-id)
                )
            )
        )
    )
)

;; Revoke a certificate (only contract owner or issuing inspector)
(define-public (revoke-certificate (certificate-id (string-ascii 32)))
    (begin
        (let ((cert-key (unwrap! (map-get? certificate-lookup certificate-id) ERR_CERTIFICATE_NOT_FOUND)))
            (let ((cert-data (unwrap! (map-get? certificates cert-key) ERR_CERTIFICATE_NOT_FOUND)))
                ;; Only contract owner or original inspector can revoke
                (asserts! 
                    (or (is-contract-owner) (is-eq tx-sender (get inspector cert-data)))
                    ERR_NOT_AUTHORIZED
                )
                
                ;; Mark certificate as revoked
                (map-set certificates cert-key 
                    (merge cert-data { status: STATUS_REVOKED })
                )
                
                (print {
                    event: "certificate-revoked",
                    certificate-id: certificate-id,
                    business: (get business cert-key),
                    revoked-by: tx-sender,
                    block-height: stacks-block-height
                })
                
                (ok true)
            )
        )
    )
)

;; Read-only functions

;; Verify certificate by ID
(define-read-only (verify-certificate (certificate-id (string-ascii 32)))
    (match (map-get? certificate-lookup certificate-id)
        cert-key 
            (match (map-get? certificates cert-key)
                cert-data 
                    (some {
                        certificate-id: certificate-id,
                        business: (get business cert-key),
                        business-name: (get business-name cert-data),
                        cert-type: (get cert-type cert-data),
                        inspector: (get inspector cert-data),
                        issue-date: (get issue-date cert-data),
                        expiration-date: (get expiration-date cert-data),
                        status: (get status cert-data),
                        inspection-score: (get inspection-score cert-data),
                        is-valid: (is-certificate-active cert-data),
                        notes: (get notes cert-data)
                    })
                none
            )
        none
    )
)

;; Get business information
(define-read-only (get-business-info (business principal))
    (map-get? businesses business)
)

;; Check if certificate is currently valid
(define-read-only (is-certificate-valid (certificate-id (string-ascii 32)))
    (match (map-get? certificate-lookup certificate-id)
        cert-key 
            (match (map-get? certificates cert-key)
                cert-data (is-certificate-active cert-data)
                false
            )
        false
    )
)

;; Get certificate details by business and type
(define-read-only (get-business-certificate (business principal) (cert-type uint) (issue-block uint))
    (map-get? certificates (generate-certificate-key business cert-type issue-block))
)

;; Get total certificates issued
(define-read-only (get-total-certificates)
    (var-get total-certificates)
)

;; Get total businesses registered
(define-read-only (get-total-businesses)
    (var-get total-businesses)
)

;; Get contract owner
(define-read-only (get-contract-owner)
    CONTRACT_OWNER
)

;; Get certificate type name
(define-read-only (get-cert-type-name (cert-type uint))
    (if (is-eq cert-type CERT_TYPE_HACCP)
        "HACCP"
        (if (is-eq cert-type CERT_TYPE_ORGANIC)
            "Organic"
            (if (is-eq cert-type CERT_TYPE_HALAL)
                "Halal"
                (if (is-eq cert-type CERT_TYPE_KOSHER)
                    "Kosher"
                    (if (is-eq cert-type CERT_TYPE_FDA_APPROVED)
                        "FDA Approved"
                        (if (is-eq cert-type CERT_TYPE_LOCAL_HEALTH)
                            "Local Health"
                            "Unknown"
                        )
                    )
                )
            )
        )
    )
)

;; title: certificate-registry
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

