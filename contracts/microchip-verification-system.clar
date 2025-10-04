;; microchip-verification-system
;; Verify pet ownership through microchip data and facilitate safe pet returns to verified owners

;; Error constants
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-microchip (err u104))
(define-constant err-verification-failed (err u105))
(define-constant err-pet-not-found (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-expired-verification (err u108))

;; Contract constants
(define-constant contract-owner tx-sender)
(define-constant verification-expiry-period u2592000) ;; 30 days in seconds
(define-constant max-verification-attempts u3)
(define-constant microchip-id-length u15)

;; Verification status constants
(define-constant status-pending u1)
(define-constant status-verified u2)
(define-constant status-failed u3)
(define-constant status-expired u4)
(define-constant status-disputed u5)

;; Data variables
(define-data-var microchip-count uint u0)
(define-data-var verification-count uint u0)
(define-data-var successful-verifications uint u0)

;; Microchip registry - maps microchip IDs to pet and owner information
(define-map microchip-registry
  { microchip-id: (string-ascii 15) }
  {
    owner: principal,
    pet-id: uint,
    pet-name: (string-ascii 50),
    breed: (string-ascii 50),
    registration-date: uint,
    last-verified: uint,
    verification-count: uint,
    status: uint,
    veterinarian: (string-ascii 100),
    emergency-contact: principal
  }
)

;; Pet ownership verification requests
(define-map verification-requests
  { request-id: uint }
  {
    microchip-id: (string-ascii 15),
    requester: principal,
    pet-finder: principal,
    location-found: (string-ascii 100),
    finder-contact: (string-ascii 100),
    verification-method: (string-ascii 50),
    proof-hash: (string-ascii 64),
    status: uint,
    created-at: uint,
    verified-at: uint,
    verifier: principal,
    notes: (string-ascii 300)
  }
)

;; Verification authority registry
(define-map authorized-verifiers
  { verifier: principal }
  {
    name: (string-ascii 100),
    credential-type: (string-ascii 50),
    authorization-date: uint,
    verification-count: uint,
    success-rate: uint,
    active: bool
  }
)

;; Veterinary clinic registry
(define-map veterinary-clinics
  { clinic-id: uint }
  {
    clinic-name: (string-ascii 100),
    address: (string-ascii 200),
    contact-info: (string-ascii 100),
    authorized-vets: (list 10 principal),
    verification-count: uint,
    registration-date: uint,
    active: bool
  }
)

;; Handover protocol records
(define-map pet-handovers
  { handover-id: uint }
  {
    microchip-id: (string-ascii 15),
    pet-finder: principal,
    verified-owner: principal,
    handover-location: (string-ascii 100),
    witness: principal,
    handover-timestamp: uint,
    proof-of-identity: (string-ascii 64),
    completion-status: uint,
    notes: (string-ascii 200)
  }
)

;; Medical history verification
(define-map medical-history
  { microchip-id: (string-ascii 15), record-id: uint }
  {
    veterinarian: principal,
    treatment-date: uint,
    treatment-type: (string-ascii 100),
    medical-notes: (string-ascii 300),
    vaccination-status: (string-ascii 100),
    health-status: (string-ascii 50),
    verified: bool
  }
)

(define-data-var clinic-count uint u0)
(define-data-var handover-count uint u0)
(define-data-var medical-record-count uint u0)

;; Private helper functions
(define-private (is-valid-microchip-id (microchip-id (string-ascii 15)))
  (and (> (len microchip-id) u0) (<= (len microchip-id) microchip-id-length))
)

(define-private (is-valid-verification-status (status uint))
  (and (>= status status-pending) (<= status status-disputed))
)

(define-private (get-next-verification-id)
  (let ((next-id (+ (var-get verification-count) u1)))
    (var-set verification-count next-id)
    next-id
  )
)

(define-private (is-authorized-verifier (verifier principal))
  (match (map-get? authorized-verifiers { verifier: verifier })
    verifier-info (get active verifier-info)
    false
  )
)

;; Read-only functions
(define-read-only (get-microchip-info (microchip-id (string-ascii 15)))
  (map-get? microchip-registry { microchip-id: microchip-id })
)

(define-read-only (get-verification-request (request-id uint))
  (map-get? verification-requests { request-id: request-id })
)

(define-read-only (get-authorized-verifier (verifier principal))
  (map-get? authorized-verifiers { verifier: verifier })
)

(define-read-only (get-veterinary-clinic (clinic-id uint))
  (map-get? veterinary-clinics { clinic-id: clinic-id })
)

(define-read-only (get-pet-handover (handover-id uint))
  (map-get? pet-handovers { handover-id: handover-id })
)

(define-read-only (get-medical-record (microchip-id (string-ascii 15)) (record-id uint))
  (map-get? medical-history { microchip-id: microchip-id, record-id: record-id })
)

(define-read-only (get-microchip-count)
  (var-get microchip-count)
)

(define-read-only (get-verification-count)
  (var-get verification-count)
)

(define-read-only (get-successful-verifications)
  (var-get successful-verifications)
)

(define-read-only (verify-ownership (microchip-id (string-ascii 15)) (claimed-owner principal))
  (match (map-get? microchip-registry { microchip-id: microchip-id })
    microchip-info (is-eq (get owner microchip-info) claimed-owner)
    false
  )
)

(define-read-only (is-verification-expired (request-id uint))
  (match (map-get? verification-requests { request-id: request-id })
    request-info
    (let ((current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
      (> (- current-time (get created-at request-info)) verification-expiry-period))
    true
  )
)

;; Public functions
(define-public (register-microchip
  (microchip-id (string-ascii 15))
  (pet-id uint)
  (pet-name (string-ascii 50))
  (breed (string-ascii 50))
  (veterinarian (string-ascii 100))
  (emergency-contact principal))
  (let ((current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Validate microchip ID
    (asserts! (is-valid-microchip-id microchip-id) err-invalid-microchip)
    ;; Check if microchip already exists
    (asserts! (is-none (map-get? microchip-registry { microchip-id: microchip-id })) err-already-exists)
    
    ;; Register the microchip
    (map-set microchip-registry
      { microchip-id: microchip-id }
      {
        owner: tx-sender,
        pet-id: pet-id,
        pet-name: pet-name,
        breed: breed,
        registration-date: current-time,
        last-verified: current-time,
        verification-count: u0,
        status: status-verified,
        veterinarian: veterinarian,
        emergency-contact: emergency-contact
      }
    )
    
    ;; Increment microchip count
    (var-set microchip-count (+ (var-get microchip-count) u1))
    
    (ok microchip-id)
  )
)

(define-public (request-ownership-verification
  (microchip-id (string-ascii 15))
  (pet-finder principal)
  (location-found (string-ascii 100))
  (finder-contact (string-ascii 100))
  (verification-method (string-ascii 50))
  (proof-hash (string-ascii 64)))
  (let ((request-id (get-next-verification-id))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Validate microchip exists
    (asserts! (is-some (map-get? microchip-registry { microchip-id: microchip-id })) err-pet-not-found)
    
    ;; Create verification request
    (map-set verification-requests
      { request-id: request-id }
      {
        microchip-id: microchip-id,
        requester: tx-sender,
        pet-finder: pet-finder,
        location-found: location-found,
        finder-contact: finder-contact,
        verification-method: verification-method,
        proof-hash: proof-hash,
        status: status-pending,
        created-at: current-time,
        verified-at: u0,
        verifier: tx-sender,
        notes: ""
      }
    )
    
    (ok request-id)
  )
)

(define-public (verify-pet-ownership
  (request-id uint)
  (verification-result bool)
  (notes (string-ascii 300)))
  (let ((request-info (unwrap! (map-get? verification-requests { request-id: request-id }) err-not-found))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Check if caller is authorized verifier
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    ;; Check if request is still pending
    (asserts! (is-eq (get status request-info) status-pending) err-invalid-status)
    ;; Check if verification is not expired
    (asserts! (not (is-verification-expired request-id)) err-expired-verification)
    
    ;; Update verification request
    (map-set verification-requests
      { request-id: request-id }
      (merge request-info
             { status: (if verification-result status-verified status-failed),
               verified-at: current-time,
               verifier: tx-sender,
               notes: notes })
    )
    
    ;; Update microchip registry
    (let ((microchip-info (unwrap! (map-get? microchip-registry { microchip-id: (get microchip-id request-info) }) err-pet-not-found)))
      (map-set microchip-registry
        { microchip-id: (get microchip-id request-info) }
        (merge microchip-info
               { last-verified: current-time,
                 verification-count: (+ (get verification-count microchip-info) u1) })
      )
    )
    
    ;; Update verifier stats
    (let ((verifier-info (unwrap! (map-get? authorized-verifiers { verifier: tx-sender }) err-not-found)))
      (map-set authorized-verifiers
        { verifier: tx-sender }
        (merge verifier-info
               { verification-count: (+ (get verification-count verifier-info) u1),
                 success-rate: (if verification-result
                                  (+ (get success-rate verifier-info) u1)
                                  (get success-rate verifier-info)) })
      )
    )
    
    ;; Update global stats
    (if verification-result
        (var-set successful-verifications (+ (var-get successful-verifications) u1))
        true
    )
    
    (ok verification-result)
  )
)

(define-public (authorize-verifier
  (verifier principal)
  (name (string-ascii 100))
  (credential-type (string-ascii 50)))
  (let ((current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Only contract owner can authorize verifiers
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    
    (map-set authorized-verifiers
      { verifier: verifier }
      {
        name: name,
        credential-type: credential-type,
        authorization-date: current-time,
        verification-count: u0,
        success-rate: u0,
        active: true
      }
    )
    
    (ok true)
  )
)

(define-public (register-veterinary-clinic
  (clinic-name (string-ascii 100))
  (address (string-ascii 200))
  (contact-info (string-ascii 100))
  (authorized-vets (list 10 principal)))
  (let ((clinic-id (+ (var-get clinic-count) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Only contract owner can register clinics
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    
    (map-set veterinary-clinics
      { clinic-id: clinic-id }
      {
        clinic-name: clinic-name,
        address: address,
        contact-info: contact-info,
        authorized-vets: authorized-vets,
        verification-count: u0,
        registration-date: current-time,
        active: true
      }
    )
    
    (var-set clinic-count clinic-id)
    (ok clinic-id)
  )
)

(define-public (initiate-pet-handover
  (microchip-id (string-ascii 15))
  (pet-finder principal)
  (handover-location (string-ascii 100))
  (witness principal)
  (proof-of-identity (string-ascii 64)))
  (let ((handover-id (+ (var-get handover-count) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Verify caller is the verified owner
    (asserts! (verify-ownership microchip-id tx-sender) err-unauthorized)
    
    (map-set pet-handovers
      { handover-id: handover-id }
      {
        microchip-id: microchip-id,
        pet-finder: pet-finder,
        verified-owner: tx-sender,
        handover-location: handover-location,
        witness: witness,
        handover-timestamp: current-time,
        proof-of-identity: proof-of-identity,
        completion-status: status-pending,
        notes: ""
      }
    )
    
    (var-set handover-count handover-id)
    (ok handover-id)
  )
)

(define-public (complete-pet-handover (handover-id uint) (notes (string-ascii 200)))
  (let ((handover-info (unwrap! (map-get? pet-handovers { handover-id: handover-id }) err-not-found)))
    ;; Only the verified owner, finder, or witness can complete the handover
    (asserts! (or (is-eq tx-sender (get verified-owner handover-info))
                  (is-eq tx-sender (get pet-finder handover-info))
                  (is-eq tx-sender (get witness handover-info)))
              err-unauthorized)
    
    (map-set pet-handovers
      { handover-id: handover-id }
      (merge handover-info
             { completion-status: status-verified,
               notes: notes })
    )
    
    (ok true)
  )
)

(define-public (add-medical-record
  (microchip-id (string-ascii 15))
  (treatment-date uint)
  (treatment-type (string-ascii 100))
  (medical-notes (string-ascii 300))
  (vaccination-status (string-ascii 100))
  (health-status (string-ascii 50)))
  (let ((record-id (+ (var-get medical-record-count) u1)))
    ;; Verify caller is authorized verifier or pet owner
    (asserts! (or (is-authorized-verifier tx-sender)
                  (verify-ownership microchip-id tx-sender))
              err-unauthorized)
    
    (map-set medical-history
      { microchip-id: microchip-id, record-id: record-id }
      {
        veterinarian: tx-sender,
        treatment-date: treatment-date,
        treatment-type: treatment-type,
        medical-notes: medical-notes,
        vaccination-status: vaccination-status,
        health-status: health-status,
        verified: (is-authorized-verifier tx-sender)
      }
    )
    
    (var-set medical-record-count record-id)
    (ok record-id)
  )
)
