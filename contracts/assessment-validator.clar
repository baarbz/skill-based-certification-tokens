;; Assessment Validator Smart Contract
;; This contract validates and processes skill assessments before certification
;; SPDX-License-Identifier: MIT

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-INVALID-ASSESSMENT (err u101))
(define-constant ERR-ASSESSMENT-NOT-FOUND (err u102))
(define-constant ERR-ALREADY-VALIDATED (err u103))
(define-constant ERR-INSUFFICIENT-SCORE (err u104))
(define-constant ERR-UNAUTHORIZED-EXAMINER (err u105))
(define-constant ERR-INVALID-THRESHOLD (err u106))
(define-constant ERR-ASSESSMENT-EXPIRED (err u107))
(define-constant ERR-INVALID-SKILL-TYPE (err u108))

;; Data Variables
(define-data-var contract-owner principal CONTRACT-OWNER)
(define-data-var next-assessment-id uint u1)
(define-data-var default-passing-threshold uint u70) ;; 70% default
(define-data-var validation-fee uint u100000) ;; 0.1 STX
(define-data-var assessment-validity-period uint u144) ;; 24 hours in blocks (assuming 10min blocks)

;; Data Maps
(define-map authorized-examiners principal bool)
(define-map skill-type-thresholds (string-ascii 50) uint)
(define-map assessments
  uint
  {
    candidate: principal,
    examiner: principal,
    skill-type: (string-ascii 50),
    score: uint,
    max-score: uint,
    submission-height: uint,
    validation-height: (optional uint),
    is-validated: bool,
    metadata: (string-utf8 256)
  }
)
(define-map candidate-assessments principal (list 50 uint))
(define-map examiner-stats principal { total-assessments: uint, total-passed: uint })

;; Initialize contract with owner as first examiner
(map-set authorized-examiners CONTRACT-OWNER true)

;; Read-only functions
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

(define-read-only (get-assessment (assessment-id uint))
  (map-get? assessments assessment-id)
)

(define-read-only (get-candidate-assessments (candidate principal))
  (default-to (list) (map-get? candidate-assessments candidate))
)

(define-read-only (is-authorized-examiner (examiner principal))
  (default-to false (map-get? authorized-examiners examiner))
)

(define-read-only (get-passing-threshold (skill-type (string-ascii 50)))
  (default-to (var-get default-passing-threshold) (map-get? skill-type-thresholds skill-type))
)

(define-read-only (get-examiner-stats (examiner principal))
  (default-to { total-assessments: u0, total-passed: u0 } (map-get? examiner-stats examiner))
)

(define-read-only (calculate-percentage (score uint) (max-score uint))
  (if (is-eq max-score u0)
    u0
    (* (/ score max-score) u100)
  )
)

(define-read-only (is-assessment-expired (assessment-id uint))
  (match (map-get? assessments assessment-id)
    assessment
    (let ((current-height block-height)
          (submission-height (get submission-height assessment))
          (validity-period (var-get assessment-validity-period)))
      (> (- current-height submission-height) validity-period)
    )
    true ;; If assessment not found, consider it expired
  )
)

(define-read-only (get-assessment-status (assessment-id uint))
  (match (map-get? assessments assessment-id)
    assessment
    (ok {
      candidate: (get candidate assessment),
      skill-type: (get skill-type assessment),
      score: (get score assessment),
      max-score: (get max-score assessment),
      percentage: (calculate-percentage (get score assessment) (get max-score assessment)),
      is-validated: (get is-validated assessment),
      is-expired: (is-assessment-expired assessment-id),
      is-passed: (and (get is-validated assessment)
                     (>= (calculate-percentage (get score assessment) (get max-score assessment))
                         (get-passing-threshold (get skill-type assessment))))
    })
    ERR-ASSESSMENT-NOT-FOUND
  )
)

;; Private functions
(define-private (update-examiner-stats (examiner principal) (passed bool))
  (let ((current-stats (get-examiner-stats examiner)))
    (map-set examiner-stats examiner
      {
        total-assessments: (+ (get total-assessments current-stats) u1),
        total-passed: (+ (get total-passed current-stats) (if passed u1 u0))
      }
    )
  )
)

(define-private (add-assessment-to-candidate (candidate principal) (assessment-id uint))
  (let ((current-list (get-candidate-assessments candidate)))
    (map-set candidate-assessments candidate
      (unwrap! (as-max-len? (append current-list assessment-id) u50) false)
    )
  )
)

;; Public functions
(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

(define-public (authorize-examiner (examiner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (map-set authorized-examiners examiner true)
    (ok true)
  )
)

(define-public (revoke-examiner (examiner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (map-set authorized-examiners examiner false)
    (ok true)
  )
)

(define-public (set-passing-threshold (skill-type (string-ascii 50)) (threshold uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (asserts! (and (>= threshold u0) (<= threshold u100)) ERR-INVALID-THRESHOLD)
    (map-set skill-type-thresholds skill-type threshold)
    (ok true)
  )
)

(define-public (set-default-threshold (threshold uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (asserts! (and (>= threshold u0) (<= threshold u100)) ERR-INVALID-THRESHOLD)
    (var-set default-passing-threshold threshold)
    (ok true)
  )
)

(define-public (submit-assessment
  (candidate principal)
  (skill-type (string-ascii 50))
  (score uint)
  (max-score uint)
  (metadata (string-utf8 256))
)
  (let ((assessment-id (var-get next-assessment-id)))
    (asserts! (is-authorized-examiner tx-sender) ERR-UNAUTHORIZED-EXAMINER)
    (asserts! (> max-score u0) ERR-INVALID-ASSESSMENT)
    (asserts! (<= score max-score) ERR-INVALID-ASSESSMENT)
    (asserts! (> (len skill-type) u0) ERR-INVALID-SKILL-TYPE)
    
    (map-set assessments assessment-id
      {
        candidate: candidate,
        examiner: tx-sender,
        skill-type: skill-type,
        score: score,
        max-score: max-score,
        submission-height: block-height,
        validation-height: none,
        is-validated: false,
        metadata: metadata
      }
    )
    
    (add-assessment-to-candidate candidate assessment-id)
    (var-set next-assessment-id (+ assessment-id u1))
    
    (ok assessment-id)
  )
)

(define-public (validate-assessment (assessment-id uint))
  (match (map-get? assessments assessment-id)
    assessment
    (let ((percentage (calculate-percentage (get score assessment) (get max-score assessment)))
          (threshold (get-passing-threshold (get skill-type assessment)))
          (passed (>= percentage threshold)))
      
      (asserts! (is-authorized-examiner tx-sender) ERR-UNAUTHORIZED-EXAMINER)
      (asserts! (not (get is-validated assessment)) ERR-ALREADY-VALIDATED)
      (asserts! (not (is-assessment-expired assessment-id)) ERR-ASSESSMENT-EXPIRED)
      
      (map-set assessments assessment-id
        (merge assessment {
          validation-height: (some block-height),
          is-validated: true
        })
      )
      
      (update-examiner-stats (get examiner assessment) passed)
      
      (ok {
        assessment-id: assessment-id,
        passed: passed,
        score: (get score assessment),
        max-score: (get max-score assessment),
        percentage: percentage,
        threshold: threshold
      })
    )
    ERR-ASSESSMENT-NOT-FOUND
  )
)

(define-public (batch-validate-assessments (assessment-ids (list 10 uint)))
  (let ((results (map validate-assessment assessment-ids)))
    (ok results)
  )
)

(define-public (update-assessment-validity-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-OWNER-ONLY)
    (var-set assessment-validity-period new-period)
    (ok true)
  )
)


;; title: assessment-validator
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

