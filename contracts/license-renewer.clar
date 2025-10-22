;; Business License Renewal Smart Contract
;; Automates business license renewals with compliance verification and fee processing

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-compliance-failed (err u105))
(define-constant err-payment-required (err u106))
(define-constant err-expired (err u107))
(define-constant err-invalid-amount (err u108))

;; Data Variables
(define-data-var license-id-nonce uint u0)
(define-data-var renewal-id-nonce uint u0)
(define-data-var grace-period-days uint u30)

;; License status constants
(define-constant status-active "active")
(define-constant status-pending "pending")
(define-constant status-expired "expired")
(define-constant status-suspended "suspended")
(define-constant status-revoked "revoked")

;; Data Maps

;; Main license registry
(define-map licenses
  { license-id: uint }
  {
    business-registration-number: (string-ascii 64),
    business-name: (string-utf8 200),
    business-type: (string-utf8 100),
    business-address: (string-utf8 256),
    owner: principal,
    issue-date: uint,
    expiry-date: uint,
    last-renewal-date: uint,
    status: (string-ascii 20),
    license-fee: uint,
    compliance-check-id: (string-ascii 64)
  }
)

;; Business registration number to license ID mapping
(define-map business-to-license
  { business-registration-number: (string-ascii 64) }
  { license-id: uint }
)

;; Compliance check records
(define-map compliance-checks
  { check-id: (string-ascii 64) }
  {
    license-id: uint,
    check-date: uint,
    status: (string-ascii 20),
    expiry-date: uint,
    notes: (string-utf8 256)
  }
)

;; Renewal history
(define-map renewal-history
  { renewal-id: uint }
  {
    license-id: uint,
    renewal-date: uint,
    previous-expiry: uint,
    new-expiry: uint,
    fee-paid: uint,
    compliance-check-id: (string-ascii 64)
  }
)

;; Payment records
(define-map payment-records
  { license-id: uint, payment-date: uint }
  {
    amount: uint,
    payment-reference: (string-ascii 64),
    paid-by: principal
  }
)

;; License renewal count
(define-map license-renewal-count
  { license-id: uint }
  { count: uint }
)

;; Read-only functions

;; Get license details by ID
(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

;; Get license by business registration number
(define-read-only (get-license-by-business-number (business-registration-number (string-ascii 64)))
  (match (map-get? business-to-license { business-registration-number: business-registration-number })
    entry (map-get? licenses { license-id: (get license-id entry) })
    none
  )
)

;; Get compliance check details
(define-read-only (get-compliance-check (check-id (string-ascii 64)))
  (map-get? compliance-checks { check-id: check-id })
)

;; Get renewal details
(define-read-only (get-renewal (renewal-id uint))
  (map-get? renewal-history { renewal-id: renewal-id })
)

;; Check if license is active
(define-read-only (is-license-active (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    license (and
      (is-eq (get status license) status-active)
      (>= (get expiry-date license) stacks-block-height)
    )
    false
  )
)

;; Check if license is in grace period
(define-read-only (is-in-grace-period (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    license (let
      (
        (days-since-expiry (- stacks-block-height (get expiry-date license)))
        (grace-period (var-get grace-period-days))
      )
      (and
        (>= stacks-block-height (get expiry-date license))
        (<= days-since-expiry grace-period)
      )
    )
    false
  )
)

;; Get total renewal count for a license
(define-read-only (get-renewal-count (license-id uint))
  (default-to u0
    (get count (map-get? license-renewal-count { license-id: license-id }))
  )
)

;; Get current license ID nonce
(define-read-only (get-license-nonce)
  (var-get license-id-nonce)
)

;; Get current renewal ID nonce
(define-read-only (get-renewal-nonce)
  (var-get renewal-id-nonce)
)

;; Get grace period days
(define-read-only (get-grace-period)
  (var-get grace-period-days)
)

;; Public functions

;; Set grace period (admin only)
(define-public (set-grace-period (days uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set grace-period-days days))
  )
)

;; Record a compliance check
(define-public (record-compliance-check
    (check-id (string-ascii 64))
    (license-id uint)
    (status (string-ascii 20))
    (expiry-date uint)
    (notes (string-utf8 256))
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? licenses { license-id: license-id })) err-not-found)
    (asserts! (is-none (map-get? compliance-checks { check-id: check-id })) err-already-exists)
    (ok (map-set compliance-checks
      { check-id: check-id }
      {
        license-id: license-id,
        check-date: stacks-block-height,
        status: status,
        expiry-date: expiry-date,
        notes: notes
      }
    ))
  )
)

;; Register a new business license
(define-public (register-license
    (business-registration-number (string-ascii 64))
    (business-name (string-utf8 200))
    (business-type (string-utf8 100))
    (business-address (string-utf8 256))
    (license-duration-days uint)
    (license-fee uint)
  )
  (let
    (
      (new-id (+ (var-get license-id-nonce) u1))
      (expiry (+ stacks-block-height license-duration-days))
    )
    ;; Check business registration number doesn't exist
    (asserts! (is-none (map-get? business-to-license { business-registration-number: business-registration-number })) err-already-exists)
    
    ;; Create license record
    (map-set licenses
      { license-id: new-id }
      {
        business-registration-number: business-registration-number,
        business-name: business-name,
        business-type: business-type,
        business-address: business-address,
        owner: tx-sender,
        issue-date: stacks-block-height,
        expiry-date: expiry,
        last-renewal-date: stacks-block-height,
        status: status-pending,
        license-fee: license-fee,
        compliance-check-id: ""
      }
    )
    
    ;; Map business number to license ID
    (map-set business-to-license
      { business-registration-number: business-registration-number }
      { license-id: new-id }
    )
    
    ;; Initialize renewal count
    (map-set license-renewal-count
      { license-id: new-id }
      { count: u0 }
    )
    
    ;; Increment nonce
    (var-set license-id-nonce new-id)
    
    (ok new-id)
  )
)

;; Record payment
(define-public (record-payment
    (license-id uint)
    (payment-amount uint)
    (payment-reference (string-ascii 64))
  )
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    ;; Verify payment amount matches license fee
    (asserts! (>= payment-amount (get license-fee license)) err-invalid-amount)
    
    ;; Record payment
    (ok (map-set payment-records
      { license-id: license-id, payment-date: stacks-block-height }
      {
        amount: payment-amount,
        payment-reference: payment-reference,
        paid-by: tx-sender
      }
    ))
  )
)

;; Activate license after payment (admin only)
(define-public (activate-license (license-id uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status license) status-pending) err-invalid-status)
    
    ;; Update license status to active
    (ok (map-set licenses
      { license-id: license-id }
      (merge license { status: status-active })
    ))
  )
)

;; Renew license
(define-public (renew-license
    (license-id uint)
    (renewal-duration-days uint)
    (compliance-check-id (string-ascii 64))
  )
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
      (compliance (unwrap! (map-get? compliance-checks { check-id: compliance-check-id }) err-compliance-failed))
      (new-renewal-id (+ (var-get renewal-id-nonce) u1))
      (current-count (get-renewal-count license-id))
      (new-expiry (+ (get expiry-date license) renewal-duration-days))
    )
    ;; Verify caller is license owner
    (asserts! (is-eq (get owner license) tx-sender) err-unauthorized)
    
    ;; Verify license is not revoked
    (asserts! (not (is-eq (get status license) status-revoked)) err-invalid-status)
    
    ;; Verify compliance check is for this license and valid
    (asserts! (is-eq (get license-id compliance) license-id) err-compliance-failed)
    (asserts! (is-eq (get status compliance) "cleared") err-compliance-failed)
    (asserts! (> (get expiry-date compliance) stacks-block-height) err-compliance-failed)
    
    ;; Update license record
    (map-set licenses
      { license-id: license-id }
      (merge license {
        expiry-date: new-expiry,
        last-renewal-date: stacks-block-height,
        status: status-active,
        compliance-check-id: compliance-check-id
      })
    )
    
    ;; Record renewal in history
    (map-set renewal-history
      { renewal-id: new-renewal-id }
      {
        license-id: license-id,
        renewal-date: stacks-block-height,
        previous-expiry: (get expiry-date license),
        new-expiry: new-expiry,
        fee-paid: (get license-fee license),
        compliance-check-id: compliance-check-id
      }
    )
    
    ;; Update renewal count
    (map-set license-renewal-count
      { license-id: license-id }
      { count: (+ current-count u1) }
    )
    
    ;; Increment renewal nonce
    (var-set renewal-id-nonce new-renewal-id)
    
    (ok new-renewal-id)
  )
)

;; Update license status (admin only)
(define-public (update-license-status
    (license-id uint)
    (new-status (string-ascii 20))
  )
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update license status
    (ok (map-set licenses
      { license-id: license-id }
      (merge license { status: new-status })
    ))
  )
)

;; Suspend license (admin only)
(define-public (suspend-license (license-id uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update status to suspended
    (ok (map-set licenses
      { license-id: license-id }
      (merge license { status: status-suspended })
    ))
  )
)

;; Revoke license (admin only)
(define-public (revoke-license (license-id uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update status to revoked
    (ok (map-set licenses
      { license-id: license-id }
      (merge license { status: status-revoked })
    ))
  )
)

;; Mark license as expired (admin only)
(define-public (mark-expired (license-id uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< (get expiry-date license) stacks-block-height) err-invalid-status)
    
    ;; Update status to expired
    (ok (map-set licenses
      { license-id: license-id }
      (merge license { status: status-expired })
    ))
  )
)

;; title: license-renewer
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

