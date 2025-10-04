;; pet-sighting-network
;; Community reporting system for pet sightings with location tracking and owner notification

;; Error constants
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-already-verified (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-duplicate-sighting (err u106))
(define-constant err-insufficient-stake (err u107))
(define-constant err-invalid-location (err u108))

;; Contract constants
(define-constant contract-owner tx-sender)
(define-constant min-stake-amount u1000)
(define-constant verification-threshold u3)
(define-constant max-sighting-distance u50000) ;; in meters
(define-constant sighting-validity-period u86400) ;; 24 hours in seconds

;; Sighting status constants
(define-constant status-pending u1)
(define-constant status-verified u2)
(define-constant status-disputed u3)
(define-constant status-expired u4)

;; Sighting confidence levels
(define-constant confidence-low u1)
(define-constant confidence-medium u2)
(define-constant confidence-high u3)
(define-constant confidence-certain u4)

;; Data variables
(define-data-var sighting-count uint u0)
(define-data-var total-verifications uint u0)
(define-data-var network-reputation uint u1000)

;; Pet sighting reports map
(define-map pet-sightings
  { sighting-id: uint }
  {
    pet-id: uint,
    reporter: principal,
    location: (string-ascii 100),
    latitude: int,
    longitude: int,
    description: (string-ascii 500),
    photo-hash: (string-ascii 64),
    confidence-level: uint,
    timestamp: uint,
    status: uint,
    verification-count: uint,
    dispute-count: uint,
    stake-amount: uint,
    reward-claimed: bool
  }
)

;; Sighting verifications map
(define-map sighting-verifications
  { sighting-id: uint, verifier: principal }
  {
    verification-type: (string-ascii 20),
    notes: (string-ascii 200),
    timestamp: uint,
    stake-amount: uint
  }
)

;; Pet location history
(define-map pet-location-history
  { pet-id: uint, location-id: uint }
  {
    latitude: int,
    longitude: int,
    reporter: principal,
    timestamp: uint,
    accuracy-radius: uint
  }
)

;; Reporter reputation system
(define-map reporter-reputation
  { reporter: principal }
  {
    total-reports: uint,
    verified-reports: uint,
    disputed-reports: uint,
    reputation-score: uint,
    total-stake: uint,
    rewards-earned: uint
  }
)

;; Location clusters for efficient searching
(define-map location-clusters
  { cluster-id: uint }
  {
    center-latitude: int,
    center-longitude: int,
    radius: uint,
    sighting-count: uint,
    last-activity: uint
  }
)

;; Pet owner notifications
(define-map owner-notifications
  { pet-id: uint, notification-id: uint }
  {
    sighting-id: uint,
    owner: principal,
    message: (string-ascii 200),
    timestamp: uint,
    read: bool,
    priority: uint
  }
)

(define-data-var location-count uint u0)
(define-data-var cluster-count uint u0)
(define-data-var notification-count uint u0)

;; Private helper functions
(define-private (is-valid-confidence (confidence uint))
  (and (>= confidence confidence-low) (<= confidence confidence-certain))
)

(define-private (is-valid-sighting-status (status uint))
  (or (is-eq status status-pending)
      (is-eq status status-verified)
      (is-eq status status-disputed)
      (is-eq status status-expired))
)

(define-private (calculate-distance (lat1 int) (lon1 int) (lat2 int) (lon2 int))
  ;; Simplified distance calculation (Manhattan distance approximation)
  (+ (if (> lat1 lat2) (- lat1 lat2) (- lat2 lat1))
     (if (> lon1 lon2) (- lon1 lon2) (- lon2 lon1)))
)

(define-private (get-next-sighting-id)
  (let ((next-id (+ (var-get sighting-count) u1)))
    (var-set sighting-count next-id)
    next-id
  )
)

(define-private (update-reporter-reputation (reporter principal) (verified bool))
  (let ((current-rep (default-to 
                      { total-reports: u0, verified-reports: u0, disputed-reports: u0, 
                        reputation-score: u500, total-stake: u0, rewards-earned: u0 }
                      (map-get? reporter-reputation { reporter: reporter }))))
    (map-set reporter-reputation
      { reporter: reporter }
      {
        total-reports: (+ (get total-reports current-rep) u1),
        verified-reports: (if verified (+ (get verified-reports current-rep) u1) (get verified-reports current-rep)),
        disputed-reports: (if verified (get disputed-reports current-rep) (+ (get disputed-reports current-rep) u1)),
        reputation-score: (if verified 
                            (+ (get reputation-score current-rep) u50)
                            (if (> (get reputation-score current-rep) u25)
                                (- (get reputation-score current-rep) u25)
                                u0)),
        total-stake: (get total-stake current-rep),
        rewards-earned: (get rewards-earned current-rep)
      }
    )
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-sighting-info (sighting-id uint))
  (map-get? pet-sightings { sighting-id: sighting-id })
)

(define-read-only (get-sighting-verification (sighting-id uint) (verifier principal))
  (map-get? sighting-verifications { sighting-id: sighting-id, verifier: verifier })
)

(define-read-only (get-pet-location-history (pet-id uint) (location-id uint))
  (map-get? pet-location-history { pet-id: pet-id, location-id: location-id })
)

(define-read-only (get-reporter-reputation (reporter principal))
  (map-get? reporter-reputation { reporter: reporter })
)

(define-read-only (get-location-cluster (cluster-id uint))
  (map-get? location-clusters { cluster-id: cluster-id })
)

(define-read-only (get-owner-notification (pet-id uint) (notification-id uint))
  (map-get? owner-notifications { pet-id: pet-id, notification-id: notification-id })
)

(define-read-only (get-sighting-count)
  (var-get sighting-count)
)

(define-read-only (get-total-verifications)
  (var-get total-verifications)
)

(define-read-only (get-network-reputation)
  (var-get network-reputation)
)

(define-read-only (is-sighting-valid (sighting-id uint))
  (match (map-get? pet-sightings { sighting-id: sighting-id })
    sighting-info
    (let ((current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
      (and (< (- current-time (get timestamp sighting-info)) sighting-validity-period)
           (not (is-eq (get status sighting-info) status-expired))))
    false
  )
)

;; Public functions
(define-public (report-pet-sighting
  (pet-id uint)
  (location (string-ascii 100))
  (latitude int)
  (longitude int)
  (description (string-ascii 500))
  (photo-hash (string-ascii 64))
  (confidence-level uint)
  (stake-amount uint))
  (let ((sighting-id (get-next-sighting-id))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Validate inputs
    (asserts! (> (len location) u0) err-invalid-location)
    (asserts! (is-valid-confidence confidence-level) err-invalid-data)
    (asserts! (>= stake-amount min-stake-amount) err-insufficient-stake)
    
    ;; Create sighting report
    (map-set pet-sightings
      { sighting-id: sighting-id }
      {
        pet-id: pet-id,
        reporter: tx-sender,
        location: location,
        latitude: latitude,
        longitude: longitude,
        description: description,
        photo-hash: photo-hash,
        confidence-level: confidence-level,
        timestamp: current-time,
        status: status-pending,
        verification-count: u0,
        dispute-count: u0,
        stake-amount: stake-amount,
        reward-claimed: false
      }
    )
    
    ;; Add to location history
    (let ((location-id (+ (var-get location-count) u1)))
      (map-set pet-location-history
        { pet-id: pet-id, location-id: location-id }
        {
          latitude: latitude,
          longitude: longitude,
          reporter: tx-sender,
          timestamp: current-time,
          accuracy-radius: u100
        }
      )
      (var-set location-count location-id)
    )
    
    ;; Update reporter reputation
    (unwrap! (update-reporter-reputation tx-sender false) (err u999))
    
    ;; Create notification for pet owner
    (let ((notification-id (+ (var-get notification-count) u1)))
      (map-set owner-notifications
        { pet-id: pet-id, notification-id: notification-id }
        {
          sighting-id: sighting-id,
          owner: tx-sender, ;; This would be the pet owner from the registry
          message: "New sighting reported for your pet",
          timestamp: current-time,
          read: false,
          priority: confidence-level
        }
      )
      (var-set notification-count notification-id)
    )
    
    (ok sighting-id)
  )
)

(define-public (verify-sighting
  (sighting-id uint)
  (verification-type (string-ascii 20))
  (notes (string-ascii 200))
  (stake-amount uint))
  (let ((sighting-info (unwrap! (map-get? pet-sightings { sighting-id: sighting-id }) err-not-found))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Validate sighting exists and is pending
    (asserts! (is-eq (get status sighting-info) status-pending) err-invalid-status)
    (asserts! (>= stake-amount min-stake-amount) err-insufficient-stake)
    
    ;; Check if already verified by this user
    (asserts! (is-none (map-get? sighting-verifications { sighting-id: sighting-id, verifier: tx-sender }))
              err-already-verified)
    
    ;; Add verification
    (map-set sighting-verifications
      { sighting-id: sighting-id, verifier: tx-sender }
      {
        verification-type: verification-type,
        notes: notes,
        timestamp: current-time,
        stake-amount: stake-amount
      }
    )
    
    ;; Update sighting verification count
    (let ((new-verification-count (+ (get verification-count sighting-info) u1)))
      (map-set pet-sightings
        { sighting-id: sighting-id }
        (merge sighting-info 
               { verification-count: new-verification-count,
                 status: (if (>= new-verification-count verification-threshold)
                            status-verified
                            status-pending) })
      )
      
      ;; Update network stats
      (var-set total-verifications (+ (var-get total-verifications) u1))
      
      ;; If verification threshold reached, update reporter reputation
      (begin
        (if (>= new-verification-count verification-threshold)
            (unwrap! (update-reporter-reputation (get reporter sighting-info) true) (err u999))
            true
        )
        (ok true)
      )
    )
  )
)

(define-public (dispute-sighting (sighting-id uint) (reason (string-ascii 200)))
  (let ((sighting-info (unwrap! (map-get? pet-sightings { sighting-id: sighting-id }) err-not-found)))
    ;; Validate sighting exists
    (asserts! (or (is-eq (get status sighting-info) status-pending)
                  (is-eq (get status sighting-info) status-verified))
              err-invalid-status)
    
    ;; Update dispute count
    (map-set pet-sightings
      { sighting-id: sighting-id }
      (merge sighting-info 
             { dispute-count: (+ (get dispute-count sighting-info) u1),
               status: status-disputed })
    )
    
    ;; Update network reputation based on disputes
    (if (> (get dispute-count sighting-info) verification-threshold)
        (var-set network-reputation 
                (if (> (var-get network-reputation) u50)
                    (- (var-get network-reputation) u50)
                    u0))
        true
    )
    
    (ok true)
  )
)

(define-public (update-sighting-status (sighting-id uint) (new-status uint))
  (let ((sighting-info (unwrap! (map-get? pet-sightings { sighting-id: sighting-id }) err-not-found)))
    ;; Only reporter or contract owner can update status
    (asserts! (or (is-eq tx-sender (get reporter sighting-info))
                  (is-eq tx-sender contract-owner))
              err-unauthorized)
    (asserts! (is-valid-sighting-status new-status) err-invalid-status)
    
    (map-set pet-sightings
      { sighting-id: sighting-id }
      (merge sighting-info { status: new-status })
    )
    
    (ok true)
  )
)

(define-public (mark-notification-read (pet-id uint) (notification-id uint))
  (let ((notification (unwrap! (map-get? owner-notifications { pet-id: pet-id, notification-id: notification-id }) err-not-found)))
    ;; Only notification owner can mark as read
    (asserts! (is-eq tx-sender (get owner notification)) err-unauthorized)
    
    (map-set owner-notifications
      { pet-id: pet-id, notification-id: notification-id }
      (merge notification { read: true })
    )
    
    (ok true)
  )
)

(define-public (create-location-cluster
  (center-latitude int)
  (center-longitude int)
  (radius uint))
  (let ((cluster-id (+ (var-get cluster-count) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
    ;; Only contract owner can create clusters
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    
    (map-set location-clusters
      { cluster-id: cluster-id }
      {
        center-latitude: center-latitude,
        center-longitude: center-longitude,
        radius: radius,
        sighting-count: u0,
        last-activity: current-time
      }
    )
    
    (var-set cluster-count cluster-id)
    (ok cluster-id)
  )
)
