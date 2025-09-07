;; Skill Token Smart Contract
;; Issues and manages skill-based certification tokens
;; SPDX-License-Identifier: MIT

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-AUTHORIZED (err u201))
(define-constant ERR-TOKEN-NOT-FOUND (err u202))
(define-constant ERR-TOKEN-EXPIRED (err u203))
(define-constant ERR-INVALID-RECIPIENT (err u204))
(define-constant ERR-TOKEN-ALREADY-EXISTS (err u205))
(define-constant ERR-INVALID-SKILL-LEVEL (err u206))
(define-constant ERR-TRANSFER-RESTRICTED (err u207))
(define-constant ERR-TOKEN-REVOKED (err u208))
(define-constant ERR-INVALID-EXPIRATION (err u209))
(define-constant ERR-INSUFFICIENT-BALANCE (err u210))

;; Token name and symbol
(define-fungible-token skill-certification-token)
(define-data-var token-name (string-ascii 32) "SkillCertToken")
(define-data-var token-symbol (string-ascii 10) "SCT")
(define-data-var token-decimals uint u6)

;; Data Variables
(define-data-var contract-owner principal CONTRACT-OWNER)
(define-data-var next-token-id uint u1)
(define-data-var total-supply uint u0)
(define-data-var minting-enabled bool true)
(define-data-var transfer-restrictions bool true)
(define-data-var default-token-validity uint u52560000) ;; ~10 years in blocks

;; Skill levels enum-like structure
(define-data-var skill-level-beginner uint u1)
(define-data-var skill-level-intermediate uint u2)
(define-data-var skill-level-advanced uint u3)
(define-data-var skill-level-expert uint u4)
(define-data-var skill-level-master uint u5)

;; Data Maps
(define-map authorized-minters principal bool)
(define-map certification-tokens
  uint
  {
    owner: principal,
    skill-type: (string-ascii 50),
    skill-level: uint,
    issuer: principal,
    issue-height: uint,
    expiry-height: uint,
    is-active: bool,
    is-transferable: bool,
    assessment-id: (optional uint),
    metadata: (string-utf8 512)
  }
)
(define-map user-tokens principal (list 100 uint))
(define-map skill-type-counts (string-ascii 50) uint)
(define-map user-skill-levels principal (list 50 { skill-type: (string-ascii 50), level: uint, token-id: uint }))
(define-map token-transfer-history uint (list 20 { from: principal, to: principal, height: uint }))
(define-map revoked-tokens uint { revoked-by: principal, revoke-height: uint, reason: (string-utf8 256) })

;; Initialize contract
(map-set authorized-minters CONTRACT-OWNER true)

;; SIP-010 Trait Implementation
(define-read-only (get-name)
  (ok (var-get token-name))
)

(define-read-only (get-symbol)
  (ok (var-get token-symbol))
)

(define-read-only (get-decimals)
  (ok (var-get token-decimals))
)

(define-read-only (get-balance (who principal))
  (ok (ft-get-balance skill-certification-token who))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply skill-certification-token))
)

(define-read-only (get-token-uri (token-id uint))
  (ok none)
)

;; Read-only functions
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

(define-read-only (get-certification-token (token-id uint))
  (map-get? certification-tokens token-id)
)

(define-read-only (get-user-tokens (user principal))
  (default-to (list) (map-get? user-tokens user))
)

(define-read-only (is-authorized-minter (minter principal))
  (default-to false (map-get? authorized-minters minter))
)

(define-read-only (get-skill-type-count (skill-type (string-ascii 50)))
  (default-to u0 (map-get? skill-type-counts skill-type))
)

(define-read-only (get-user-skill-levels (user principal))
  (default-to (list) (map-get? user-skill-levels user))
)

(define-read-only (is-token-valid (token-id uint))
  (match (map-get? certification-tokens token-id)
    token
    (and
      (get is-active token)
      (< block-height (get expiry-height token))
      (is-none (map-get? revoked-tokens token-id))
    )
    false
  )
)

(define-read-only (get-token-transfer-history (token-id uint))
  (default-to (list) (map-get? token-transfer-history token-id))
)

(define-read-only (is-token-revoked (token-id uint))
  (is-some (map-get? revoked-tokens token-id))
)

(define-read-only (get-skill-level-name (level uint))
  (if (is-eq level u1) "Beginner"
    (if (is-eq level u2) "Intermediate"
      (if (is-eq level u3) "Advanced"
        (if (is-eq level u4) "Expert"
          (if (is-eq level u5) "Master" "Unknown")
        )
      )
    )
  )
)

;; Private functions
(define-private (add-token-to-user (user principal) (token-id uint))
  (let ((current-tokens (get-user-tokens user)))
    (map-set user-tokens user
      (unwrap! (as-max-len? (append current-tokens token-id) u100) false)
    )
  )
)

(define-private (update-skill-type-count (skill-type (string-ascii 50)))
  (let ((current-count (get-skill-type-count skill-type)))
    (map-set skill-type-counts skill-type (+ current-count u1))
  )
)

(define-private (update-user-skill-level (user principal) (skill-type (string-ascii 50)) (level uint) (token-id uint))
  (let ((current-levels (get-user-skill-levels user))
        (new-entry { skill-type: skill-type, level: level, token-id: token-id }))
    (map-set user-skill-levels user
      (unwrap! (as-max-len? (append current-levels new-entry) u50) false)
    )
  )
)

(define-private (add-transfer-record (token-id uint) (from principal) (to principal))
  (let ((current-history (get-token-transfer-history token-id))
        (new-record { from: from, to: to, height: block-height }))
    (map-set token-transfer-history token-id
      (unwrap! (as-max-len? (append current-history new-record) u20) false)
    )
  )
)

;; Public functions
(define-public (transfer (amount uint) (from principal) (to principal) (memo (optional (buff 34))))
  (begin
    (asserts! (not (var-get transfer-restrictions)) ERR-TRANSFER-RESTRICTED)
    (asserts! (is-eq tx-sender from) ERR-NOT-AUTHORIZED)
    (ft-transfer? skill-certification-token amount from to)
  )
)

(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

(define-public (authorize-minter (minter principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (map-set authorized-minters minter true)
    (ok true)
  )
)

(define-public (revoke-minter (minter principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (map-set authorized-minters minter false)
    (ok true)
  )
)

(define-public (mint-certification
  (recipient principal)
  (skill-type (string-ascii 50))
  (skill-level uint)
  (assessment-id (optional uint))
  (expiry-blocks (optional uint))
  (metadata (string-utf8 512))
)
  (let ((token-id (var-get next-token-id))
        (expiry-height (+ block-height (default-to (var-get default-token-validity) expiry-blocks)))
        (token-amount u1000000)) ;; 1 token with 6 decimals
    
    (asserts! (var-get minting-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized-minter tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= skill-level u1) (<= skill-level u5)) ERR-INVALID-SKILL-LEVEL)
    (asserts! (> (len skill-type) u0) ERR-INVALID-SKILL-LEVEL)
    
    ;; Mint the fungible token
    (try! (ft-mint? skill-certification-token token-amount recipient))
    
    ;; Store certification details
    (map-set certification-tokens token-id
      {
        owner: recipient,
        skill-type: skill-type,
        skill-level: skill-level,
        issuer: tx-sender,
        issue-height: block-height,
        expiry-height: expiry-height,
        is-active: true,
        is-transferable: false, ;; Certifications are non-transferable by default
        assessment-id: assessment-id,
        metadata: metadata
      }
    )
    
    ;; Update tracking maps
    (add-token-to-user recipient token-id)
    (update-skill-type-count skill-type)
    (update-user-skill-level recipient skill-type skill-level token-id)
    
    (var-set next-token-id (+ token-id u1))
    (var-set total-supply (+ (var-get total-supply) u1))
    
    (ok token-id)
  )
)

(define-public (revoke-certification (token-id uint) (reason (string-utf8 256)))
  (match (map-get? certification-tokens token-id)
    token
    (begin
      (asserts! (or (is-eq tx-sender (var-get contract-owner))
                   (is-eq tx-sender (get issuer token))) ERR-NOT-AUTHORIZED)
      (asserts! (not (is-token-revoked token-id)) ERR-TOKEN-REVOKED)
      
      ;; Mark as revoked
      (map-set revoked-tokens token-id
        {
          revoked-by: tx-sender,
          revoke-height: block-height,
          reason: reason
        }
      )
      
      ;; Deactivate token
      (map-set certification-tokens token-id
        (merge token { is-active: false })
      )
      
      (ok true)
    )
    ERR-TOKEN-NOT-FOUND
  )
)

(define-public (extend-certification-expiry (token-id uint) (additional-blocks uint))
  (match (map-get? certification-tokens token-id)
    token
    (begin
      (asserts! (or (is-eq tx-sender (var-get contract-owner))
                   (is-eq tx-sender (get issuer token))) ERR-NOT-AUTHORIZED)
      (asserts! (is-token-valid token-id) ERR-TOKEN-EXPIRED)
      
      (map-set certification-tokens token-id
        (merge token {
          expiry-height: (+ (get expiry-height token) additional-blocks)
        })
      )
      
      (ok true)
    )
    ERR-TOKEN-NOT-FOUND
  )
)

(define-public (set-transfer-restrictions (enabled bool))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (var-set transfer-restrictions enabled)
    (ok true)
  )
)

(define-public (set-minting-enabled (enabled bool))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (var-set minting-enabled enabled)
    (ok true)
  )
)

(define-public (batch-mint-certifications
  (recipients (list 10 principal))
  (skill-type (string-ascii 50))
  (skill-level uint)
  (metadata (string-utf8 512))
)
  (begin
    (asserts! (is-authorized-minter tx-sender) ERR-NOT-AUTHORIZED)
    (ok "Batch minting functionality available - process recipients individually")
  )
)

