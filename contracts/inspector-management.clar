;; SafeFood Inspector Management Contract
;; Manages certified food safety inspectors and their credentials

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INSPECTOR_NOT_FOUND (err u101))
(define-constant ERR_INSPECTOR_ALREADY_EXISTS (err u102))
(define-constant ERR_INSPECTOR_SUSPENDED (err u103))
(define-constant ERR_INVALID_CERTIFICATE_TYPE (err u104))
(define-constant ERR_INVALID_INPUT (err u105))

;; Inspector status types
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_SUSPENDED u2)
(define-constant STATUS_REVOKED u3)

;; Certificate types that inspectors can be certified for
(define-constant CERT_TYPE_HACCP u1)
(define-constant CERT_TYPE_ORGANIC u2)
(define-constant CERT_TYPE_HALAL u3)
(define-constant CERT_TYPE_KOSHER u4)
(define-constant CERT_TYPE_FDA_APPROVED u5)
(define-constant CERT_TYPE_LOCAL_HEALTH u6)

;; Data structures
(define-map inspectors 
    principal 
    {
        name: (string-ascii 50),
        license-number: (string-ascii 20),
        certification-types: (list 10 uint),
        status: uint,
        registered-at: uint,
        certificates-issued: uint,
        last-activity: uint
    }
)

;; Track total number of inspectors
(define-data-var total-inspectors uint u0)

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

(define-private (validate-cert-types (cert-types (list 10 uint)))
    (fold check-cert-type cert-types true)
)

(define-private (check-cert-type (cert-type uint) (acc bool))
    (and acc (is-valid-cert-type cert-type))
)

(define-private (is-string-valid-50 (str (string-ascii 50)))
    (> (len str) u0)
)

(define-private (is-string-valid-20 (str (string-ascii 20)))
    (> (len str) u0)
)

;; Public functions

;; Register a new inspector (only contract owner can do this)
(define-public (register-inspector 
    (inspector principal)
    (name (string-ascii 50))
    (license-number (string-ascii 20))
    (certification-types (list 10 uint))
)
    (begin
        ;; Validate inputs
        (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
        (asserts! (is-string-valid-50 name) ERR_INVALID_INPUT)
        (asserts! (is-string-valid-20 license-number) ERR_INVALID_INPUT)
        (asserts! (validate-cert-types certification-types) ERR_INVALID_CERTIFICATE_TYPE)
        (asserts! (is-none (map-get? inspectors inspector)) ERR_INSPECTOR_ALREADY_EXISTS)
        
        ;; Store inspector data
        (map-set inspectors inspector {
            name: name,
            license-number: license-number,
            certification-types: certification-types,
            status: STATUS_ACTIVE,
            registered-at: stacks-block-height,
            certificates-issued: u0,
            last-activity: stacks-block-height
        })
        
        ;; Increment total inspector count
        (var-set total-inspectors (+ (var-get total-inspectors) u1))
        
        (print {
            event: "inspector-registered",
            inspector: inspector,
            name: name,
            license-number: license-number,
            block-height: stacks-block-height
        })
        
        (ok inspector)
    )
)

;; Suspend an inspector (only contract owner)
(define-public (suspend-inspector (inspector principal))
    (begin
        (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
        (let ((inspector-data (unwrap! (map-get? inspectors inspector) ERR_INSPECTOR_NOT_FOUND)))
            (map-set inspectors inspector 
                (merge inspector-data { status: STATUS_SUSPENDED })
            )
            
            (print {
                event: "inspector-suspended",
                inspector: inspector,
                block-height: stacks-block-height
            })
            
            (ok true)
        )
    )
)

;; Reactivate a suspended inspector (only contract owner)
(define-public (reactivate-inspector (inspector principal))
    (begin
        (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
        (let ((inspector-data (unwrap! (map-get? inspectors inspector) ERR_INSPECTOR_NOT_FOUND)))
            (map-set inspectors inspector 
                (merge inspector-data { status: STATUS_ACTIVE })
            )
            
            (print {
                event: "inspector-reactivated",
                inspector: inspector,
                block-height: stacks-block-height
            })
            
            (ok true)
        )
    )
)

;; Revoke an inspector permanently (only contract owner)
(define-public (revoke-inspector (inspector principal))
    (begin
        (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
        (let ((inspector-data (unwrap! (map-get? inspectors inspector) ERR_INSPECTOR_NOT_FOUND)))
            (map-set inspectors inspector 
                (merge inspector-data { status: STATUS_REVOKED })
            )
            
            (print {
                event: "inspector-revoked",
                inspector: inspector,
                block-height: stacks-block-height
            })
            
            (ok true)
        )
    )
)

;; Update inspector activity (called when they issue certificates)
(define-public (update-inspector-activity (inspector principal))
    (begin
        (let ((inspector-data (unwrap! (map-get? inspectors inspector) ERR_INSPECTOR_NOT_FOUND)))
            (asserts! (is-eq (get status inspector-data) STATUS_ACTIVE) ERR_INSPECTOR_SUSPENDED)
            
            (map-set inspectors inspector 
                (merge inspector-data {
                    certificates-issued: (+ (get certificates-issued inspector-data) u1),
                    last-activity: stacks-block-height
                })
            )
            
            (ok true)
        )
    )
)

;; Read-only functions

;; Get inspector information
(define-read-only (get-inspector-info (inspector principal))
    (map-get? inspectors inspector)
)

;; Check if inspector is active
(define-read-only (is-inspector-active (inspector principal))
    (match (map-get? inspectors inspector)
        inspector-data (is-eq (get status inspector-data) STATUS_ACTIVE)
        false
    )
)

;; Check if inspector can issue specific certificate type
(define-read-only (can-inspector-issue-cert-type (inspector principal) (cert-type uint))
    (match (map-get? inspectors inspector)
        inspector-data 
            (and 
                (is-eq (get status inspector-data) STATUS_ACTIVE)
                (is-some (index-of (get certification-types inspector-data) cert-type))
            )
        false
    )
)

;; Get total number of inspectors
(define-read-only (get-total-inspectors)
    (var-get total-inspectors)
)

;; Get inspector statistics
(define-read-only (get-inspector-stats (inspector principal))
    (match (map-get? inspectors inspector)
        inspector-data (some {
            certificates-issued: (get certificates-issued inspector-data),
            last-activity: (get last-activity inspector-data),
            status: (get status inspector-data),
            registered-at: (get registered-at inspector-data)
        })
        none
    )
)

;; Get contract owner
(define-read-only (get-contract-owner)
    CONTRACT_OWNER
)

;; title: inspector-management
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

