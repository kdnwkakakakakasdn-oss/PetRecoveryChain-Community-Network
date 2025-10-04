;; lost-pet-alert-registry
;; Register lost pets with photos, microchip data, and last known location for community search coordination

;; Error constants
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-location (err u105))
(define-constant err-missing-data (err u106))

;; Contract constants
(define-constant contract-owner tx-sender)
(define-constant max-description-length u500)
(define-constant max-location-length u100)
(define-constant max-photo-hash-length u64)
(define-constant max-microchip-length u15)

;; Pet status constants
(define-constant status-lost u1)
(define-constant status-found u2)
(define-constant status-reunited u3)
(define-constant status-inactive u4)

;; Data variables
(define-data-var pet-count uint u0)
(define-data-var active-alerts uint u0)

;; Pet information map
(define-map pet-registry
  { pet-id: uint }
  {
    owner: principal,
    pet-name: (string-ascii 50),
    species: (string-ascii 20),
    breed: (string-ascii 50),
    color: (string-ascii 30),
    size: (string-ascii 20),
    age: uint,
    description: (string-ascii 500),
    microchip-id: (string-ascii 15),
    photo-hash: (string-ascii 64),
    last-seen-location: (string-ascii 100),
    last-seen-timestamp: uint,
    status: uint,
    reward-amount: uint,
    created-at: uint,
    updated-at: uint
  }
)

;; Owner's pets mapping
(define-map owner-pets
  { owner: principal }
  { pet-ids: (list 50 uint) }
)

;; Pet search coordinates
(define-map pet-coordinates
  { pet-id: uint }
  {
    latitude: int,
    longitude: int,
    search-radius: uint
  }
)

;; Pet medical information
(define-map pet-medical-info
  { pet-id: uint }
  {
    medical-conditions: (string-ascii 200),
    medications: (string-ascii 200),
    veterinarian: (string-ascii 100),
    emergency-contact: principal
  }
)

;; Search activity log
(define-map search-activity
  { pet-id: uint, activity-id: uint }
  {
    reporter: principal,
    activity-type: (string-ascii 20),
    location: (string-ascii 100),
    description: (string-ascii 300),
    timestamp: uint,
    verified: bool
  }
)

(define-data-var activity-count uint u0)

;; Private helper functions
(define-private (is-valid-status (status uint))
  (or (is-eq status status-lost)
      (is-eq status status-found)
      (is-eq status status-reunited)
      (is-eq status status-inactive))
)

(define-private (get-next-pet-id)
  (let ((next-id (+ (var-get pet-count) u1)))
    (var-set pet-count next-id)
    next-id
  )
)

(define-private (add-pet-to-owner (owner principal) (pet-id uint))
  (let ((current-pets (default-to { pet-ids: (list) } (map-get? owner-pets { owner: owner }))))
    (map-set owner-pets
      { owner: owner }
      { pet-ids: (unwrap! (as-max-len? (append (get pet-ids current-pets) pet-id) u50) (err u999)) }
    )
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-pet-info (pet-id uint))
  (map-get? pet-registry { pet-id: pet-id })
)

(define-read-only (get-pet-coordinates (pet-id uint))
  (map-get? pet-coordinates { pet-id: pet-id })
)

(define-read-only (get-pet-medical-info (pet-id uint))
  (map-get? pet-medical-info { pet-id: pet-id })
)

(define-read-only (get-owner-pets (owner principal))
  (map-get? owner-pets { owner: owner })
)

(define-read-only (get-pet-count)
  (var-get pet-count)
)

(define-read-only (get-active-alerts)
  (var-get active-alerts)
)

(define-read-only (get-search-activity (pet-id uint) (activity-id uint))
  (map-get? search-activity { pet-id: pet-id, activity-id: activity-id })
)

(define-read-only (is-pet-owner (pet-id uint) (caller principal))
  (match (map-get? pet-registry { pet-id: pet-id })
    pet-info (is-eq (get owner pet-info) caller)
    false
  )
)

;; Public functions
(define-public (register-lost-pet
  (pet-name (string-ascii 50))
  (species (string-ascii 20))
  (breed (string-ascii 50))
  (color (string-ascii 30))
  (size (string-ascii 20))
  (age uint)
  (description (string-ascii 500))
  (microchip-id (string-ascii 15))
  (photo-hash (string-ascii 64))
  (last-seen-location (string-ascii 100))
  (reward-amount uint)
  (latitude int)
  (longitude int)
  (search-radius uint))
  (let ((pet-id (get-next-pet-id))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Validate inputs
    (asserts! (> (len pet-name) u0) err-missing-data)
    (asserts! (> (len species) u0) err-missing-data)
    (asserts! (> (len last-seen-location) u0) err-invalid-location)
    
    ;; Register the pet
    (map-set pet-registry
      { pet-id: pet-id }
      {
        owner: tx-sender,
        pet-name: pet-name,
        species: species,
        breed: breed,
        color: color,
        size: size,
        age: age,
        description: description,
        microchip-id: microchip-id,
        photo-hash: photo-hash,
        last-seen-location: last-seen-location,
        last-seen-timestamp: current-time,
        status: status-lost,
        reward-amount: reward-amount,
        created-at: current-time,
        updated-at: current-time
      }
    )
    
    ;; Set coordinates
    (map-set pet-coordinates
      { pet-id: pet-id }
      {
        latitude: latitude,
        longitude: longitude,
        search-radius: search-radius
      }
    )
    
    ;; Add to owner's pet list
    (try! (add-pet-to-owner tx-sender pet-id))
    
    ;; Increment active alerts
    (var-set active-alerts (+ (var-get active-alerts) u1))
    
    (ok pet-id)
  )
)

(define-public (update-pet-status (pet-id uint) (new-status uint))
  (let ((pet-info (unwrap! (map-get? pet-registry { pet-id: pet-id }) err-not-found))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Verify ownership
    (asserts! (is-eq (get owner pet-info) tx-sender) err-unauthorized)
    ;; Validate status
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    ;; Update active alerts count
    (if (and (is-eq (get status pet-info) status-lost) (not (is-eq new-status status-lost)))
        (var-set active-alerts (- (var-get active-alerts) u1))
        true
    )
    
    (if (and (not (is-eq (get status pet-info) status-lost)) (is-eq new-status status-lost))
        (var-set active-alerts (+ (var-get active-alerts) u1))
        true
    )
    
    ;; Update pet status
    (map-set pet-registry
      { pet-id: pet-id }
      (merge pet-info { status: new-status, updated-at: current-time })
    )
    
    (ok true)
  )
)

(define-public (add-medical-info
  (pet-id uint)
  (medical-conditions (string-ascii 200))
  (medications (string-ascii 200))
  (veterinarian (string-ascii 100))
  (emergency-contact principal))
  (let ((pet-info (unwrap! (map-get? pet-registry { pet-id: pet-id }) err-not-found)))
    ;; Verify ownership
    (asserts! (is-eq (get owner pet-info) tx-sender) err-unauthorized)
    
    (map-set pet-medical-info
      { pet-id: pet-id }
      {
        medical-conditions: medical-conditions,
        medications: medications,
        veterinarian: veterinarian,
        emergency-contact: emergency-contact
      }
    )
    
    (ok true)
  )
)

(define-public (update-reward (pet-id uint) (new-reward uint))
  (let ((pet-info (unwrap! (map-get? pet-registry { pet-id: pet-id }) err-not-found))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Verify ownership
    (asserts! (is-eq (get owner pet-info) tx-sender) err-unauthorized)
    
    (map-set pet-registry
      { pet-id: pet-id }
      (merge pet-info { reward-amount: new-reward, updated-at: current-time })
    )
    
    (ok true)
  )
)

(define-public (log-search-activity
  (pet-id uint)
  (activity-type (string-ascii 20))
  (location (string-ascii 100))
  (description (string-ascii 300)))
  (let ((activity-id (+ (var-get activity-count) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Verify pet exists
    (asserts! (is-some (map-get? pet-registry { pet-id: pet-id })) err-not-found)
    
    (map-set search-activity
      { pet-id: pet-id, activity-id: activity-id }
      {
        reporter: tx-sender,
        activity-type: activity-type,
        location: location,
        description: description,
        timestamp: current-time,
        verified: false
      }
    )
    
    (var-set activity-count activity-id)
    
    (ok activity-id)
  )
)
