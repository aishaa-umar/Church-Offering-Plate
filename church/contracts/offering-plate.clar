;; Church Offering Plate Smart Contract
;; A decentralized system for church offerings, tithes, and donations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-insufficient-balance (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-not-authorized (err u103))
(define-constant err-pastor-not-found (err u104))
(define-constant err-campaign-not-found (err u105))
(define-constant err-campaign-ended (err u106))
(define-constant err-already-exists (err u107))

;; Data Variables
(define-data-var total-offerings uint u0)
(define-data-var total-tithes uint u0)
(define-data-var next-campaign-id uint u1)
(define-data-var treasury-balance uint u0)

;; Data Maps
(define-map member-offerings principal uint)
(define-map member-tithes principal uint)
(define-map pastors principal bool)
(define-map campaigns 
  uint 
  {
    name: (string-ascii 100),
    goal: uint,
    raised: uint,
    creator: principal,
    active: bool,
    end-block: uint
  }
)
(define-map campaign-donors {campaign-id: uint, donor: principal} uint)
(define-map withdrawal-requests 
  {pastor: principal, request-id: uint}
  {
    amount: uint,
    reason: (string-ascii 200),
    approved: bool,
    processed: bool,
    block-height: uint
  }
)

;; Read-only functions
(define-read-only (get-total-offerings)
  (var-get total-offerings)
)

(define-read-only (get-total-tithes)
  (var-get total-tithes)
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (get-member-offerings (member principal))
  (default-to u0 (map-get? member-offerings member))
)

(define-read-only (get-member-tithes (member principal))
  (default-to u0 (map-get? member-tithes member))
)

(define-read-only (is-pastor (address principal))
  (default-to false (map-get? pastors address))
)

(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns campaign-id)
)

(define-read-only (get-campaign-donation (campaign-id uint) (donor principal))
  (default-to u0 (map-get? campaign-donors {campaign-id: campaign-id, donor: donor}))
)

;; Private functions
(define-private (add-to-treasury (amount uint))
  (begin
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    true
  )
)

;; Public functions - Offerings
(define-public (give-offering (amount uint))
  (let
    (
      (current-offerings (get-member-offerings tx-sender))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set member-offerings tx-sender (+ current-offerings amount))
    (var-set total-offerings (+ (var-get total-offerings) amount))
    (add-to-treasury amount)
    (ok amount)
  )
)

(define-public (give-tithe (amount uint))
  (let
    (
      (current-tithes (get-member-tithes tx-sender))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set member-tithes tx-sender (+ current-tithes amount))
    (var-set total-tithes (+ (var-get total-tithes) amount))
    (add-to-treasury amount)
    (ok amount)
  )
)

;; Campaign Management
(define-public (create-campaign (name (string-ascii 100)) (goal uint) (duration uint))
  (let
    (
      (campaign-id (var-get next-campaign-id))
      (validated-name name)
    )
    (asserts! (> goal u0) err-invalid-amount)
    (asserts! (> duration u0) err-invalid-amount)
    (asserts! (> (len validated-name) u0) err-invalid-amount)
    (map-set campaigns campaign-id
      {
        name: validated-name,
        goal: goal,
        raised: u0,
        creator: tx-sender,
        active: true,
        end-block: (+ block-height duration)
      }
    )
    (var-set next-campaign-id (+ campaign-id u1))
    (ok campaign-id)
  )
)

(define-public (donate-to-campaign (campaign-id uint) (amount uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns campaign-id) err-campaign-not-found))
      (current-donation (get-campaign-donation campaign-id tx-sender))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (get active campaign) err-campaign-ended)
    (asserts! (<= block-height (get end-block campaign)) err-campaign-ended)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set campaign-donors {campaign-id: campaign-id, donor: tx-sender} 
      (+ current-donation amount))
    (map-set campaigns campaign-id
      (merge campaign {raised: (+ (get raised campaign) amount)})
    )
    (add-to-treasury amount)
    (ok amount)
  )
)

(define-public (close-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns campaign-id) err-campaign-not-found))
    )
    (asserts! (or (is-eq tx-sender (get creator campaign)) 
                  (is-eq tx-sender contract-owner)) err-not-authorized)
    (map-set campaigns campaign-id (merge campaign {active: false}))
    (ok true)
  )
)

;; Pastor Management
(define-public (add-pastor (pastor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? pastors pastor)) err-already-exists)
    (map-set pastors pastor true)
    (ok true)
  )
)

(define-public (remove-pastor (pastor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? pastors pastor)) err-pastor-not-found)
    (map-delete pastors pastor)
    (ok true)
  )
)

;; Withdrawal Functions
(define-public (withdraw-funds (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= amount (var-get treasury-balance)) err-insufficient-balance)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok amount)
  )
)

(define-public (emergency-withdraw (recipient principal))
  (let
    (
      (balance (var-get treasury-balance))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> balance u0) err-insufficient-balance)
    (try! (as-contract (stx-transfer? balance tx-sender recipient)))
    (var-set treasury-balance u0)
    (ok balance)
  )
)

;; Distribution to multiple recipients
(define-public (distribute-funds (recipients (list 10 {recipient: principal, amount: uint})))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (fold distribute-to-recipient recipients (ok u0))
  )
)

(define-private (distribute-to-recipient 
  (recipient-data {recipient: principal, amount: uint})
  (previous-response (response uint uint)))
  (match previous-response
    success
      (let
        (
          (amount (get amount recipient-data))
          (recipient (get recipient recipient-data))
        )
        (if (and (> amount u0) (<= amount (var-get treasury-balance)))
          (match (as-contract (stx-transfer? amount tx-sender recipient))
            ok-transfer 
              (begin
                (var-set treasury-balance (- (var-get treasury-balance) amount))
                (ok (+ success amount))
              )
            err-transfer (err err-transfer)
          )
          previous-response
        )
      )
    error (err error)
  )
)

;; Get contract balance
(define-read-only (get-contract-balance)
  (stx-get-balance (as-contract tx-sender))
)