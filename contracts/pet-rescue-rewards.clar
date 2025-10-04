;; pet-rescue-rewards
;; Token rewards for community members helping locate lost pets and facilitating safe reunions

;; Error constants
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-reward-already-claimed (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-reward-not-active (err u107))
(define-constant err-self-reward (err u108))

;; Contract constants
(define-constant contract-owner tx-sender)
(define-constant token-name "PetRescueToken")
(define-constant token-symbol "PRT")
(define-constant token-decimals u6)
(define-constant initial-supply u1000000000000) ;; 1M tokens with 6 decimals

;; Reward tier constants
(define-constant reward-sighting u50000) ;; 50 PRT for sighting report
(define-constant reward-verification u100000) ;; 100 PRT for sighting verification
(define-constant reward-recovery u500000) ;; 500 PRT for successful recovery
(define-constant reward-handover u200000) ;; 200 PRT for facilitating handover

;; Staking constants
(define-constant min-stake-amount u10000) ;; 10 PRT minimum stake
(define-constant stake-lock-period u604800) ;; 7 days in seconds

;; Reward status constants
(define-constant status-pending u1)
(define-constant status-approved u2)
(define-constant status-paid u3)
(define-constant status-disputed u4)
(define-constant status-expired u5)

;; Data variables
(define-data-var total-supply uint initial-supply)
(define-data-var reward-pool uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var reward-count uint u0)
(define-data-var stake-count uint u0)

;; Token balances
(define-map token-balances
  { holder: principal }
  { balance: uint }
)

;; Reward distribution tracking
(define-map reward-claims
  { reward-id: uint }
  {
    recipient: principal,
    reward-type: (string-ascii 30),
    amount: uint,
    pet-id: uint,
    activity-id: uint,
    created-at: uint,
    approved-at: uint,
    paid-at: uint,
    status: uint,
    approver: principal,
    notes: (string-ascii 200)
  }
)

;; Community staking system
(define-map community-stakes
  { stake-id: uint }
  {
    staker: principal,
    amount: uint,
    activity-type: (string-ascii 20),
    pet-id: uint,
    stake-timestamp: uint,
    unlock-timestamp: uint,
    claimed: bool,
    slashed: bool,
    reputation-boost: uint
  }
)

;; Reputation system
(define-map user-reputation
  { user: principal }
  {
    total-contributions: uint,
    successful-activities: uint,
    reputation-score: uint,
    total-rewards-earned: uint,
    total-stakes: uint,
    last-activity: uint,
    tier-level: uint
  }
)

;; Community fund contributions
(define-map fund-contributions
  { contributor: principal }
  {
    total-contributed: uint,
    contribution-count: uint,
    last-contribution: uint
  }
)

;; Reward multipliers based on reputation
(define-map reputation-multipliers
  { tier-level: uint }
  { multiplier: uint }
)

;; Initialize contract
(map-set token-balances { holder: contract-owner } { balance: initial-supply })
(map-set reputation-multipliers { tier-level: u1 } { multiplier: u100 })
(map-set reputation-multipliers { tier-level: u2 } { multiplier: u125 })
(map-set reputation-multipliers { tier-level: u3 } { multiplier: u150 })
(map-set reputation-multipliers { tier-level: u4 } { multiplier: u175 })
(map-set reputation-multipliers { tier-level: u5 } { multiplier: u200 })

;; Private helper functions
(define-private (get-balance (holder principal))
  (default-to u0 (get balance (map-get? token-balances { holder: holder })))
)

(define-private (set-balance (holder principal) (new-balance uint))
  (map-set token-balances { holder: holder } { balance: new-balance })
)

(define-private (transfer-tokens (from principal) (to principal) (amount uint))
  (let ((from-balance (get-balance from))
        (to-balance (get-balance to)))
    (if (>= from-balance amount)
        (begin
          (set-balance from (- from-balance amount))
          (set-balance to (+ to-balance amount))
          (ok true)
        )
        (err err-insufficient-balance)
    )
  )
)

(define-private (calculate-reward-with-multiplier (base-amount uint) (recipient principal))
  (let ((user-rep (default-to 
                   { total-contributions: u0, successful-activities: u0, reputation-score: u0, 
                     total-rewards-earned: u0, total-stakes: u0, last-activity: u0, tier-level: u1 }
                   (map-get? user-reputation { user: recipient }))))
    (let ((multiplier (default-to u100 (get multiplier (map-get? reputation-multipliers { tier-level: (get tier-level user-rep) })))))
      (/ (* base-amount multiplier) u100)
    )
  )
)

(define-private (update-user-reputation (user principal) (reward-amount uint) (successful bool))
  (let ((current-rep (default-to 
                      { total-contributions: u0, successful-activities: u0, reputation-score: u0, 
                        total-rewards-earned: u0, total-stakes: u0, last-activity: u0, tier-level: u1 }
                      (map-get? user-reputation { user: user })))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    (let ((new-tier (if (> (+ (get successful-activities current-rep) (if successful u1 u0)) u20) u5
                        (if (> (+ (get successful-activities current-rep) (if successful u1 u0)) u15) u4
                            (if (> (+ (get successful-activities current-rep) (if successful u1 u0)) u10) u3
                                (if (> (+ (get successful-activities current-rep) (if successful u1 u0)) u5) u2 u1))))))
      (map-set user-reputation
        { user: user }
        {
          total-contributions: (+ (get total-contributions current-rep) u1),
          successful-activities: (+ (get successful-activities current-rep) (if successful u1 u0)),
          reputation-score: (if successful 
                              (+ (get reputation-score current-rep) u10)
                              (get reputation-score current-rep)),
          total-rewards-earned: (+ (get total-rewards-earned current-rep) reward-amount),
          total-stakes: (get total-stakes current-rep),
          last-activity: current-time,
          tier-level: new-tier
        }
      )
    )
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-token-balance (holder principal))
  (get-balance holder)
)

(define-read-only (get-total-supply)
  (var-get total-supply)
)

(define-read-only (get-reward-pool)
  (var-get reward-pool)
)

(define-read-only (get-total-rewards-distributed)
  (var-get total-rewards-distributed)
)

(define-read-only (get-reward-claim (reward-id uint))
  (map-get? reward-claims { reward-id: reward-id })
)

(define-read-only (get-community-stake (stake-id uint))
  (map-get? community-stakes { stake-id: stake-id })
)

(define-read-only (get-user-reputation (user principal))
  (map-get? user-reputation { user: user })
)

(define-read-only (get-fund-contributions (contributor principal))
  (map-get? fund-contributions { contributor: contributor })
)

(define-read-only (get-reputation-multiplier (tier-level uint))
  (map-get? reputation-multipliers { tier-level: tier-level })
)

(define-read-only (calculate-reward-amount (reward-type (string-ascii 30)) (recipient principal))
  (let ((base-amount (if (is-eq reward-type "sighting")
                        reward-sighting
                        (if (is-eq reward-type "verification")
                            reward-verification
                            (if (is-eq reward-type "recovery")
                                reward-recovery
                                (if (is-eq reward-type "handover")
                                    reward-handover
                                    u0))))))
    (calculate-reward-with-multiplier base-amount recipient)
  )
)

;; Public functions
(define-public (transfer (amount uint) (recipient principal))
  (if (> amount u0)
      (transfer-tokens tx-sender recipient amount)
      (err err-invalid-amount)
  )
)

(define-public (contribute-to-reward-pool (amount uint))
  (if (> amount u0)
      (let ((sender-balance (get-balance tx-sender)))
        (if (>= sender-balance amount)
            (begin
              (set-balance tx-sender (- sender-balance amount))
              (var-set reward-pool (+ (var-get reward-pool) amount))
              
              ;; Update contributor tracking
              (let ((current-contrib (default-to 
                                     { total-contributed: u0, contribution-count: u0, last-contribution: u0 }
                                     (map-get? fund-contributions { contributor: tx-sender })))
                    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
                (map-set fund-contributions
                  { contributor: tx-sender }
                  {
                    total-contributed: (+ (get total-contributed current-contrib) amount),
                    contribution-count: (+ (get contribution-count current-contrib) u1),
                    last-contribution: current-time
                  }
                )
              )
              (ok amount)
            )
            (err err-insufficient-balance)
        )
      )
      (err err-invalid-amount)
  )
)

(define-public (request-reward
  (reward-type (string-ascii 30))
  (pet-id uint)
  (activity-id uint)
  (notes (string-ascii 200)))
  (let ((reward-id (+ (var-get reward-count) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (reward-amount (calculate-reward-amount reward-type tx-sender)))
    ;; Validate reward amount
    (asserts! (> reward-amount u0) err-invalid-amount)
    
    ;; Create reward claim
    (map-set reward-claims
      { reward-id: reward-id }
      {
        recipient: tx-sender,
        reward-type: reward-type,
        amount: reward-amount,
        pet-id: pet-id,
        activity-id: activity-id,
        created-at: current-time,
        approved-at: u0,
        paid-at: u0,
        status: status-pending,
        approver: tx-sender,
        notes: notes
      }
    )
    
    (var-set reward-count reward-id)
    (ok reward-id)
  )
)

(define-public (approve-reward (reward-id uint))
  (let ((reward-claim (unwrap! (map-get? reward-claims { reward-id: reward-id }) err-not-found))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Only contract owner can approve rewards
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    ;; Check if reward is pending
    (asserts! (is-eq (get status reward-claim) status-pending) err-invalid-status)
    
    ;; Update reward status
    (map-set reward-claims
      { reward-id: reward-id }
      (merge reward-claim
             { status: status-approved,
               approved-at: current-time,
               approver: tx-sender })
    )
    
    (ok true)
  )
)

(define-public (claim-reward (reward-id uint))
  (let ((reward-claim (unwrap! (map-get? reward-claims { reward-id: reward-id }) err-not-found))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (reward-amount (get amount reward-claim)))
    ;; Check if caller is the recipient
    (asserts! (is-eq tx-sender (get recipient reward-claim)) err-unauthorized)
    ;; Check if reward is approved
    (asserts! (is-eq (get status reward-claim) status-approved) err-invalid-status)
    ;; Check if reward pool has sufficient funds
    (asserts! (>= (var-get reward-pool) reward-amount) err-insufficient-balance)
    
    ;; Transfer tokens from reward pool to recipient
    (var-set reward-pool (- (var-get reward-pool) reward-amount))
    (set-balance tx-sender (+ (get-balance tx-sender) reward-amount))
    
    ;; Update reward status
    (map-set reward-claims
      { reward-id: reward-id }
      (merge reward-claim
             { status: status-paid,
               paid-at: current-time })
    )
    
    ;; Update statistics
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward-amount))
    
    ;; Update user reputation
    (unwrap! (update-user-reputation tx-sender reward-amount true) (err u999))
    
    (ok reward-amount)
  )
)

(define-public (stake-tokens
  (amount uint)
  (activity-type (string-ascii 20))
  (pet-id uint))
  (let ((stake-id (+ (var-get stake-count) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (sender-balance (get-balance tx-sender)))
    ;; Validate stake amount
    (asserts! (>= amount min-stake-amount) err-invalid-amount)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    
    ;; Transfer tokens to stake
    (set-balance tx-sender (- sender-balance amount))
    
    ;; Create stake record
    (map-set community-stakes
      { stake-id: stake-id }
      {
        staker: tx-sender,
        amount: amount,
        activity-type: activity-type,
        pet-id: pet-id,
        stake-timestamp: current-time,
        unlock-timestamp: (+ current-time stake-lock-period),
        claimed: false,
        slashed: false,
        reputation-boost: (/ amount u10000)
      }
    )
    
    ;; Update user reputation
    (let ((current-rep (default-to 
                        { total-contributions: u0, successful-activities: u0, reputation-score: u0, 
                          total-rewards-earned: u0, total-stakes: u0, last-activity: u0, tier-level: u1 }
                        (map-get? user-reputation { user: tx-sender }))))
      (map-set user-reputation
        { user: tx-sender }
        (merge current-rep
               { total-stakes: (+ (get total-stakes current-rep) amount),
                 last-activity: current-time })
      )
    )
    
    (var-set stake-count stake-id)
    (ok stake-id)
  )
)

(define-public (unstake-tokens (stake-id uint))
  (let ((stake-info (unwrap! (map-get? community-stakes { stake-id: stake-id }) err-not-found))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Check if caller is the staker
    (asserts! (is-eq tx-sender (get staker stake-info)) err-unauthorized)
    ;; Check if stake is not already claimed
    (asserts! (not (get claimed stake-info)) err-reward-already-claimed)
    ;; Check if stake is not slashed
    (asserts! (not (get slashed stake-info)) err-invalid-status)
    ;; Check if unlock period has passed
    (asserts! (>= current-time (get unlock-timestamp stake-info)) err-invalid-status)
    
    ;; Return staked tokens to staker
    (set-balance tx-sender (+ (get-balance tx-sender) (get amount stake-info)))
    
    ;; Mark stake as claimed
    (map-set community-stakes
      { stake-id: stake-id }
      (merge stake-info { claimed: true })
    )
    
    (ok (get amount stake-info))
  )
)

(define-public (slash-stake (stake-id uint) (reason (string-ascii 100)))
  (let ((stake-info (unwrap! (map-get? community-stakes { stake-id: stake-id }) err-not-found)))
    ;; Only contract owner can slash stakes
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    ;; Check if stake is not already claimed or slashed
    (asserts! (not (get claimed stake-info)) err-reward-already-claimed)
    (asserts! (not (get slashed stake-info)) err-invalid-status)
    
    ;; Add slashed amount to reward pool
    (var-set reward-pool (+ (var-get reward-pool) (get amount stake-info)))
    
    ;; Mark stake as slashed
    (map-set community-stakes
      { stake-id: stake-id }
      (merge stake-info { slashed: true })
    )
    
    ;; Update user reputation (penalty)
    (unwrap! (update-user-reputation (get staker stake-info) u0 false) (err u999))
    
    (ok (get amount stake-info))
  )
)
