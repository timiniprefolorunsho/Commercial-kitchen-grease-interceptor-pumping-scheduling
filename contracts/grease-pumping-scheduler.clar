;; Grease Pumping Scheduler Contract
;; Manages grease interceptor pumping schedules, service coordination, compliance tracking, and waste hauler management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-service-incomplete (err u105))
(define-constant err-not-scheduled (err u106))

;; Data Variables
(define-data-var facility-count uint u0)
(define-data-var hauler-count uint u0)
(define-data-var schedule-count uint u0)
(define-data-var service-count uint u0)

;; Data Maps

;; Facility Registry
(define-map facilities
  { facility-id: uint }
  {
    name: (string-ascii 100),
    location: (string-ascii 200),
    capacity-gallons: uint,
    frequency: (string-ascii 20),
    last-service-date: uint,
    next-service-due: uint,
    active: bool,
    owner: principal,
    registered-at: uint
  }
)

;; Waste Hauler Registry
(define-map haulers
  { hauler: principal }
  {
    company-name: (string-ascii 100),
    license-number: (string-ascii 50),
    active: bool,
    services-completed: uint,
    registered-at: uint
  }
)

;; Service Schedules
(define-map service-schedules
  { schedule-id: uint }
  {
    facility-id: uint,
    hauler: principal,
    scheduled-date: uint,
    scheduled-time: uint,
    status: (string-ascii 20),
    created-by: principal,
    created-at: uint
  }
)

;; Service Records
(define-map service-records
  { service-id: uint }
  {
    schedule-id: uint,
    facility-id: uint,
    hauler: principal,
    service-date: uint,
    volume-pumped: uint,
    disposal-site: (string-ascii 100),
    manifest-number: (string-ascii 50),
    notes: (string-ascii 500),
    completed-at: uint
  }
)

;; Compliance Tracking
(define-map compliance-records
  { facility-id: uint, period: uint }
  {
    services-required: uint,
    services-completed: uint,
    compliant: bool,
    violation-count: uint,
    last-checked: uint
  }
)

;; Facility Schedules Mapping
(define-map facility-schedules
  { facility-id: uint }
  { schedule-ids: (list 100 uint) }
)

;; Hauler Schedules Mapping
(define-map hauler-schedules
  { hauler: principal }
  { schedule-ids: (list 100 uint) }
)

;; Read-only functions

(define-read-only (get-facility (facility-id uint))
  (map-get? facilities { facility-id: facility-id })
)

(define-read-only (get-hauler (hauler principal))
  (map-get? haulers { hauler: hauler })
)

(define-read-only (get-schedule (schedule-id uint))
  (map-get? service-schedules { schedule-id: schedule-id })
)

(define-read-only (get-service-record (service-id uint))
  (map-get? service-records { service-id: service-id })
)

(define-read-only (get-compliance (facility-id uint) (period uint))
  (map-get? compliance-records { facility-id: facility-id, period: period })
)

(define-read-only (get-facility-schedules (facility-id uint))
  (default-to { schedule-ids: (list) }
    (map-get? facility-schedules { facility-id: facility-id }))
)

(define-read-only (get-hauler-schedules (hauler principal))
  (default-to { schedule-ids: (list) }
    (map-get? hauler-schedules { hauler: hauler }))
)

(define-read-only (get-facility-count)
  (var-get facility-count)
)

(define-read-only (get-hauler-count)
  (var-get hauler-count)
)

(define-read-only (get-schedule-count)
  (var-get schedule-count)
)

(define-read-only (get-service-count)
  (var-get service-count)
)

(define-read-only (is-hauler-active (hauler principal))
  (match (map-get? haulers { hauler: hauler })
    record (get active record)
    false
  )
)

;; Private functions

(define-private (is-valid-facility (facility-id uint))
  (is-some (map-get? facilities { facility-id: facility-id }))
)

(define-private (is-facility-owner (facility-id uint) (caller principal))
  (match (map-get? facilities { facility-id: facility-id })
    facility (is-eq (get owner facility) caller)
    false
  )
)

;; Public functions

;; Register facility
(define-public (register-facility
  (facility-id uint)
  (name (string-ascii 100))
  (location (string-ascii 200))
  (capacity-gallons uint)
  (frequency (string-ascii 20))
)
  (let
    (
      (new-count (+ (var-get facility-count) u1))
    )
    (asserts! (is-none (map-get? facilities { facility-id: facility-id })) err-already-exists)
    (asserts! (> capacity-gallons u0) err-invalid-input)
    
    (map-set facilities
      { facility-id: facility-id }
      {
        name: name,
        location: location,
        capacity-gallons: capacity-gallons,
        frequency: frequency,
        last-service-date: u0,
        next-service-due: (+ block-height u4320),  ;; ~30 days default
        active: true,
        owner: tx-sender,
        registered-at: block-height
      }
    )
    (var-set facility-count new-count)
    (ok facility-id)
  )
)

;; Register hauler
(define-public (register-hauler
  (hauler principal)
  (company-name (string-ascii 100))
  (license-number (string-ascii 50))
)
  (let
    (
      (new-count (+ (var-get hauler-count) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? haulers { hauler: hauler })) err-already-exists)
    
    (map-set haulers
      { hauler: hauler }
      {
        company-name: company-name,
        license-number: license-number,
        active: true,
        services-completed: u0,
        registered-at: block-height
      }
    )
    (var-set hauler-count new-count)
    (ok hauler)
  )
)

;; Schedule pumping service
(define-public (schedule-pumping
  (facility-id uint)
  (hauler principal)
  (scheduled-date uint)
  (scheduled-time uint)
)
  (let
    (
      (schedule-id (+ (var-get schedule-count) u1))
      (facility-schedule-list (get schedule-ids (get-facility-schedules facility-id)))
      (hauler-schedule-list (get schedule-ids (get-hauler-schedules hauler)))
    )
    (asserts! (is-valid-facility facility-id) err-not-found)
    (asserts! (or (is-facility-owner facility-id tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (is-hauler-active hauler) err-not-found)
    
    (map-set service-schedules
      { schedule-id: schedule-id }
      {
        facility-id: facility-id,
        hauler: hauler,
        scheduled-date: scheduled-date,
        scheduled-time: scheduled-time,
        status: "scheduled",
        created-by: tx-sender,
        created-at: block-height
      }
    )
    
    ;; Update facility schedules
    (map-set facility-schedules
      { facility-id: facility-id }
      { schedule-ids: (unwrap! (as-max-len? (append facility-schedule-list schedule-id) u100) err-invalid-input) }
    )
    
    ;; Update hauler schedules
    (map-set hauler-schedules
      { hauler: hauler }
      { schedule-ids: (unwrap! (as-max-len? (append hauler-schedule-list schedule-id) u100) err-invalid-input) }
    )
    
    (var-set schedule-count schedule-id)
    (ok schedule-id)
  )
)

;; Complete service and generate record
(define-public (confirm-service
  (schedule-id uint)
  (volume-pumped uint)
  (disposal-site (string-ascii 100))
  (manifest-number (string-ascii 50))
  (notes (string-ascii 500))
)
  (let
    (
      (service-id (+ (var-get service-count) u1))
      (schedule (unwrap! (map-get? service-schedules { schedule-id: schedule-id }) err-not-found))
      (facility-id (get facility-id schedule))
      (hauler (get hauler schedule))
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-not-found))
      (hauler-info (unwrap! (map-get? haulers { hauler: hauler }) err-not-found))
    )
    (asserts! (is-eq tx-sender hauler) err-unauthorized)
    (asserts! (is-eq (get status schedule) "scheduled") err-service-incomplete)
    
    ;; Create service record
    (map-set service-records
      { service-id: service-id }
      {
        schedule-id: schedule-id,
        facility-id: facility-id,
        hauler: hauler,
        service-date: block-height,
        volume-pumped: volume-pumped,
        disposal-site: disposal-site,
        manifest-number: manifest-number,
        notes: notes,
        completed-at: block-height
      }
    )
    
    ;; Update schedule status
    (map-set service-schedules
      { schedule-id: schedule-id }
      (merge schedule { status: "completed" })
    )
    
    ;; Update facility last service and next due
    (map-set facilities
      { facility-id: facility-id }
      (merge facility {
        last-service-date: block-height,
        next-service-due: (+ block-height u4320)  ;; ~30 days
      })
    )
    
    ;; Update hauler service count
    (map-set haulers
      { hauler: hauler }
      (merge hauler-info { services-completed: (+ (get services-completed hauler-info) u1) })
    )
    
    (var-set service-count service-id)
    (ok service-id)
  )
)

;; Track compliance
(define-public (track-compliance
  (facility-id uint)
  (period uint)
  (services-required uint)
  (services-completed uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-facility facility-id) err-not-found)
    
    (ok (map-set compliance-records
      { facility-id: facility-id, period: period }
      {
        services-required: services-required,
        services-completed: services-completed,
        compliant: (>= services-completed services-required),
        violation-count: (if (>= services-completed services-required) u0 u1),
        last-checked: block-height
      }
    ))
  )
)

;; Update facility status
(define-public (update-facility-status (facility-id uint) (active bool))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-not-found))
    )
    (asserts! (or (is-facility-owner facility-id tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
    
    (ok (map-set facilities
      { facility-id: facility-id }
      (merge facility { active: active })
    ))
  )
)

;; Update hauler status
(define-public (update-hauler-status (hauler principal) (active bool))
  (let
    (
      (hauler-info (unwrap! (map-get? haulers { hauler: hauler }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (ok (map-set haulers
      { hauler: hauler }
      (merge hauler-info { active: active })
    ))
  )
)

;; Cancel scheduled service
(define-public (cancel-schedule (schedule-id uint))
  (let
    (
      (schedule (unwrap! (map-get? service-schedules { schedule-id: schedule-id }) err-not-found))
      (facility-id (get facility-id schedule))
    )
    (asserts! (or (is-facility-owner facility-id tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (is-eq (get status schedule) "scheduled") err-service-incomplete)
    
    (ok (map-set service-schedules
      { schedule-id: schedule-id }
      (merge schedule { status: "cancelled" })
    ))
  )
)


;; title: grease-pumping-scheduler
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

