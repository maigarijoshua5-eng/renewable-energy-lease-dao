;; Renewable Energy Equipment Lease DAO
;; A decentralized platform for leasing solar panels, wind turbines, and battery systems

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-equipment-unavailable (err u105))
(define-constant err-lease-active (err u106))
(define-constant err-payment-insufficient (err u107))
(define-constant err-lease-not-active (err u108))
(define-constant err-invalid-duration (err u109))
(define-constant err-already-voted (err u110))
(define-constant err-proposal-not-found (err u111))
(define-constant err-proposal-expired (err u112))
(define-constant err-not-member (err u113))
(define-constant err-invalid-equipment-type (err u114))
(define-constant err-maintenance-not-due (err u115))

;; Equipment types
(define-constant equipment-type-solar u1)
(define-constant equipment-type-wind u2)
(define-constant equipment-type-battery u3)

;; Platform fee (2%)
(define-constant platform-fee-percentage u2)

;; Data Variables
(define-data-var equipment-id-nonce uint u0)
(define-data-var lease-id-nonce uint u0)
(define-data-var proposal-id-nonce uint u0)
(define-data-var total-platform-fees uint u0)
(define-data-var dao-treasury uint u0)

;; Equipment structure
(define-map equipment
  { equipment-id: uint }
  {
    owner: principal,
    equipment-type: uint,
    capacity: uint,
    manufacture-year: uint,
    location: (string-ascii 100),
    daily-rate: uint,
    security-deposit: uint,
    is-available: bool,
    total-lease-days: uint,
    maintenance-count: uint,
    certification-valid: bool,
    registration-block: uint
  }
)

;; Lease agreement structure
(define-map leases
  { lease-id: uint }
  {
    equipment-id: uint,
    lessee: principal,
    owner: principal,
    daily-rate: uint,
    security-deposit: uint,
    start-block: uint,
    duration-days: uint,
    total-paid: uint,
    is-active: bool,
    last-payment-block: uint,
    termination-block: uint,
    payment-count: uint
  }
)

;; DAO member structure
(define-map dao-members
  { member: principal }
  {
    voting-power: uint,
    total-votes-cast: uint,
    equipment-owned: uint,
    leases-completed: uint,
    member-since: uint,
    reputation-score: uint
  }
)

;; Governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    proposal-type: (string-ascii 50),
    description: (string-ascii 500),
    parameter-value: uint,
    votes-for: uint,
    votes-against: uint,
    expiration-block: uint,
    executed: bool,
    created-block: uint
  }
)

;; Vote tracking
(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, voting-power: uint }
)

;; Equipment earnings tracking
(define-map equipment-earnings
  { equipment-id: uint }
  { total-earned: uint, withdrawn: uint, pending: uint }
)

;; Maintenance records
(define-map maintenance-logs
  { equipment-id: uint, maintenance-index: uint }
  {
    performed-by: principal,
    performed-at-block: uint,
    maintenance-type: (string-ascii 100),
    cost: uint,
    notes: (string-ascii 200)
  }
)

;; Payment history
(define-map payment-history
  { lease-id: uint, payment-index: uint }
  {
    amount: uint,
    paid-by: principal,
    paid-at-block: uint,
    days-covered: uint
  }
)

;; Equipment availability tracking
(define-map equipment-availability
  { equipment-id: uint }
  { available-from-block: uint }
)

;; Private Functions

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount platform-fee-percentage) u100)
)

(define-private (calculate-owner-payment (amount uint))
  (- amount (calculate-platform-fee amount))
)

(define-private (is-valid-equipment-type (equipment-type uint))
  (or (is-eq equipment-type equipment-type-solar)
      (or (is-eq equipment-type equipment-type-wind)
          (is-eq equipment-type equipment-type-battery)))
)

(define-private (update-member-stats (member principal) (equipment-count uint) (lease-count uint))
  (let (
    (existing-member (map-get? dao-members { member: member }))
    (member-info (match existing-member
      found-member found-member
      { voting-power: u1, total-votes-cast: u0, equipment-owned: u0, 
        leases-completed: u0, member-since: u0, reputation-score: u100 }))
  )
    (map-set dao-members
      { member: member }
      (merge member-info {
        equipment-owned: (+ (get equipment-owned member-info) equipment-count),
        leases-completed: (+ (get leases-completed member-info) lease-count)
      })
    )
  )
)

;; Public Functions

;; Register new renewable energy equipment
(define-public (register-equipment 
  (equipment-type uint)
  (capacity uint)
  (manufacture-year uint)
  (location (string-ascii 100))
  (daily-rate uint)
  (security-deposit uint))
  (begin
    (asserts! (is-valid-equipment-type equipment-type) err-invalid-equipment-type)
    (asserts! (> capacity u0) err-invalid-amount)
    (asserts! (> daily-rate u0) err-invalid-amount)
    (asserts! (>= security-deposit daily-rate) err-invalid-amount)
    
    (let (
      (new-equipment-id (+ (var-get equipment-id-nonce) u1))
    )
      (map-set equipment
        { equipment-id: new-equipment-id }
        {
          owner: tx-sender,
          equipment-type: equipment-type,
          capacity: capacity,
          manufacture-year: manufacture-year,
          location: location,
          daily-rate: daily-rate,
          security-deposit: security-deposit,
          is-available: true,
          total-lease-days: u0,
          maintenance-count: u0,
          certification-valid: true,
          registration-block: stacks-block-height
        }
      )
      
      (map-set equipment-earnings
        { equipment-id: new-equipment-id }
        { total-earned: u0, withdrawn: u0, pending: u0 }
      )
      
      (map-set equipment-availability
        { equipment-id: new-equipment-id }
        { available-from-block: stacks-block-height }
      )
      
      (var-set equipment-id-nonce new-equipment-id)
      (update-member-stats tx-sender u1 u0)
      (ok new-equipment-id)
    )
  )
)

;; Create lease agreement
(define-public (create-lease (equipment-id uint) (duration-days uint))
  (let (
    (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    (new-lease-id (+ (var-get lease-id-nonce) u1))
    (total-deposit (get security-deposit equipment-data))
  )
    (asserts! (get is-available equipment-data) err-equipment-unavailable)
    (asserts! (> duration-days u0) err-invalid-duration)
    (asserts! (not (is-eq tx-sender (get owner equipment-data))) err-unauthorized)
    
    ;; Transfer security deposit
    (try! (stx-transfer? total-deposit tx-sender (as-contract tx-sender)))
    
    (map-set leases
      { lease-id: new-lease-id }
      {
        equipment-id: equipment-id,
        lessee: tx-sender,
        owner: (get owner equipment-data),
        daily-rate: (get daily-rate equipment-data),
        security-deposit: total-deposit,
        start-block: stacks-block-height,
        duration-days: duration-days,
        total-paid: u0,
        is-active: true,
        last-payment-block: stacks-block-height,
        termination-block: u0,
        payment-count: u0
      }
    )
    
    ;; Mark equipment as unavailable
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { is-available: false })
    )
    
    (var-set lease-id-nonce new-lease-id)
    (ok new-lease-id)
  )
)

;; Make lease payment
(define-public (make-payment (lease-id uint) (days-to-pay uint))
  (let (
    (lease-data (unwrap! (map-get? leases { lease-id: lease-id }) err-not-found))
    (payment-amount (* (get daily-rate lease-data) days-to-pay))
    (platform-fee (calculate-platform-fee payment-amount))
    (owner-payment (calculate-owner-payment payment-amount))
    (equipment-id (get equipment-id lease-data))
    (earnings-data (unwrap! (map-get? equipment-earnings { equipment-id: equipment-id }) err-not-found))
  )
    (asserts! (get is-active lease-data) err-lease-not-active)
    (asserts! (is-eq tx-sender (get lessee lease-data)) err-unauthorized)
    (asserts! (> payment-amount u0) err-invalid-amount)
    
    ;; Transfer payment to contract
    (try! (stx-transfer? payment-amount tx-sender (as-contract tx-sender)))
    
    ;; Update equipment earnings
    (map-set equipment-earnings
      { equipment-id: equipment-id }
      {
        total-earned: (+ (get total-earned earnings-data) owner-payment),
        withdrawn: (get withdrawn earnings-data),
        pending: (+ (get pending earnings-data) owner-payment)
      }
    )
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    (var-set dao-treasury (+ (var-get dao-treasury) platform-fee))
    
    ;; Record payment
    (let ((payment-count (get payment-count lease-data)))
      (map-set payment-history
        { lease-id: lease-id, payment-index: (+ payment-count u1) }
        {
          amount: payment-amount,
          paid-by: tx-sender,
          paid-at-block: stacks-block-height,
          days-covered: days-to-pay
        }
      )
    )
    
    ;; Update lease
    (map-set leases
      { lease-id: lease-id }
      (merge lease-data {
        total-paid: (+ (get total-paid lease-data) payment-amount),
        last-payment-block: stacks-block-height,
        payment-count: (+ (get payment-count lease-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Terminate lease
(define-public (terminate-lease (lease-id uint))
  (let (
    (lease-data (unwrap! (map-get? leases { lease-id: lease-id }) err-not-found))
    (equipment-id (get equipment-id lease-data))
    (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
  )
    (asserts! (get is-active lease-data) err-lease-not-active)
    (asserts! (or (is-eq tx-sender (get lessee lease-data))
                  (is-eq tx-sender (get owner lease-data))) err-unauthorized)
    
    ;; Return security deposit to lessee
    (try! (as-contract (stx-transfer? (get security-deposit lease-data) tx-sender (get lessee lease-data))))
    
    ;; Update lease status
    (map-set leases
      { lease-id: lease-id }
      (merge lease-data {
        is-active: false,
        termination-block: stacks-block-height
      })
    )
    
    ;; Mark equipment as available
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data {
        is-available: true,
        total-lease-days: (+ (get total-lease-days equipment-data) (get duration-days lease-data))
      })
    )
    
    (map-set equipment-availability
      { equipment-id: equipment-id }
      { available-from-block: stacks-block-height }
    )
    
    (update-member-stats (get lessee lease-data) u0 u1)
    (ok true)
  )
)

;; Withdraw equipment earnings
(define-public (withdraw-earnings (equipment-id uint))
  (let (
    (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    (earnings-data (unwrap! (map-get? equipment-earnings { equipment-id: equipment-id }) err-not-found))
    (pending-amount (get pending earnings-data))
  )
    (asserts! (is-eq tx-sender (get owner equipment-data)) err-unauthorized)
    (asserts! (> pending-amount u0) err-invalid-amount)
    
    ;; Transfer earnings to owner
    (try! (as-contract (stx-transfer? pending-amount tx-sender (get owner equipment-data))))
    
    ;; Update earnings record
    (map-set equipment-earnings
      { equipment-id: equipment-id }
      {
        total-earned: (get total-earned earnings-data),
        withdrawn: (+ (get withdrawn earnings-data) pending-amount),
        pending: u0
      }
    )
    
    (ok pending-amount)
  )
)

;; Submit maintenance record
(define-public (submit-maintenance 
  (equipment-id uint)
  (maintenance-type (string-ascii 100))
  (cost uint)
  (notes (string-ascii 200)))
  (let (
    (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    (maintenance-index (+ (get maintenance-count equipment-data) u1))
  )
    (asserts! (is-eq tx-sender (get owner equipment-data)) err-unauthorized)
    
    (map-set maintenance-logs
      { equipment-id: equipment-id, maintenance-index: maintenance-index }
      {
        performed-by: tx-sender,
        performed-at-block: stacks-block-height,
        maintenance-type: maintenance-type,
        cost: cost,
        notes: notes
      }
    )
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data {
        maintenance-count: maintenance-index
      })
    )
    
    (ok maintenance-index)
  )
)

;; Create governance proposal
(define-public (create-proposal
  (proposal-type (string-ascii 50))
  (description (string-ascii 500))
  (parameter-value uint)
  (voting-period uint))
  (let (
    (new-proposal-id (+ (var-get proposal-id-nonce) u1))
    (member-data (unwrap! (map-get? dao-members { member: tx-sender }) err-not-member))
  )
    (map-set proposals
      { proposal-id: new-proposal-id }
      {
        proposer: tx-sender,
        proposal-type: proposal-type,
        description: description,
        parameter-value: parameter-value,
        votes-for: u0,
        votes-against: u0,
        expiration-block: (+ stacks-block-height voting-period),
        executed: false,
        created-block: stacks-block-height
      }
    )
    
    (var-set proposal-id-nonce new-proposal-id)
    (ok new-proposal-id)
  )
)

;; Vote on proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let (
    (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    (member-data (unwrap! (map-get? dao-members { member: tx-sender }) err-not-member))
    (voting-power (get voting-power member-data))
  )
    (asserts! (< stacks-block-height (get expiration-block proposal-data)) err-proposal-expired)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
    
    ;; Record vote
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote-for, voting-power: voting-power }
    )
    
    ;; Update proposal vote counts
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal-data {
        votes-for: (if vote-for (+ (get votes-for proposal-data) voting-power) (get votes-for proposal-data)),
        votes-against: (if vote-for (get votes-against proposal-data) (+ (get votes-against proposal-data) voting-power))
      })
    )
    
    ;; Update member stats
    (map-set dao-members
      { member: tx-sender }
      (merge member-data {
        total-votes-cast: (+ (get total-votes-cast member-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-equipment-details (equipment-id uint))
  (map-get? equipment { equipment-id: equipment-id })
)

(define-read-only (get-lease-info (lease-id uint))
  (map-get? leases { lease-id: lease-id })
)

(define-read-only (get-equipment-earnings (equipment-id uint))
  (map-get? equipment-earnings { equipment-id: equipment-id })
)

(define-read-only (get-member-info (member principal))
  (map-get? dao-members { member: member })
)

(define-read-only (get-proposal-details (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-maintenance-record (equipment-id uint) (maintenance-index uint))
  (map-get? maintenance-logs { equipment-id: equipment-id, maintenance-index: maintenance-index })
)

(define-read-only (get-payment-record (lease-id uint) (payment-index uint))
  (map-get? payment-history { lease-id: lease-id, payment-index: payment-index })
)

(define-read-only (check-equipment-availability (equipment-id uint))
  (match (map-get? equipment { equipment-id: equipment-id })
    equipment-data (ok (get is-available equipment-data))
    err-not-found
  )
)

(define-read-only (calculate-payment-due (lease-id uint) (days uint))
  (match (map-get? leases { lease-id: lease-id })
    lease-data (ok (* (get daily-rate lease-data) days))
    err-not-found
  )
)

(define-read-only (get-platform-stats)
  (ok {
    total-equipment: (var-get equipment-id-nonce),
    total-leases: (var-get lease-id-nonce),
    total-proposals: (var-get proposal-id-nonce),
    platform-fees-collected: (var-get total-platform-fees),
    dao-treasury-balance: (var-get dao-treasury)
  })
)

(define-read-only (get-equipment-availability-info (equipment-id uint))
  (map-get? equipment-availability { equipment-id: equipment-id })
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

;; title: renewable-energy-lease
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

