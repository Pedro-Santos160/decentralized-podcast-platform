;; Creator Empowerment Contract
;; Manages creator-controlled monetization, governance, collaboration, and analytics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-invalid-percentage (err u106))

;; Data Variables
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee
(define-data-var total-creators uint u0)
(define-data-var total-revenue uint u0)
(define-data-var governance-proposal-counter uint u0)

;; Data Maps
(define-map creators
  principal
  {
    podcast-name: (string-ascii 100),
    total-earned: uint,
    supporter-count: uint,
    is-verified: bool,
    join-block: uint,
    revenue-share-percentage: uint
  }
)

(define-map listener-support
  { listener: principal, creator: principal }
  {
    total-supported: uint,
    last-support-block: uint,
    support-count: uint
  }
)

(define-map creator-analytics
  principal
  {
    total-plays: uint,
    total-downloads: uint,
    total-shares: uint,
    engagement-score: uint
  }
)

(define-map governance-proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    votes-for: uint,
    votes-against: uint,
    status: (string-ascii 20),
    created-block: uint
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  bool
)

(define-map collaboration-invites
  { from-creator: principal, to-creator: principal }
  {
    message: (string-utf8 200),
    status: (string-ascii 20),
    created-block: uint
  }
)

;; Public Functions

;; Register as a creator
(define-public (register-creator (podcast-name (string-ascii 100)))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? creators caller)) err-already-exists)
    (map-set creators caller {
      podcast-name: podcast-name,
      total-earned: u0,
      supporter-count: u0,
      is-verified: false,
      join-block: stacks-block-height,
      revenue-share-percentage: u95
    })
    (var-set total-creators (+ (var-get total-creators) u1))
    (ok true)
  )
)

;; Support a creator with STX
(define-public (support-creator (creator principal) (amount uint))
  (let
    (
      (caller tx-sender)
      (creator-data (unwrap! (map-get? creators creator) err-not-found))
      (platform-fee (/ (* amount (var-get platform-fee-percentage)) u100))
      (creator-amount (- amount platform-fee))
      (support-record (default-to 
        { total-supported: u0, last-support-block: u0, support-count: u0 }
        (map-get? listener-support { listener: caller, creator: creator })
      ))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    (try! (as-contract (stx-transfer? creator-amount tx-sender creator)))
    
    ;; Update creator data
    (map-set creators creator (merge creator-data {
      total-earned: (+ (get total-earned creator-data) creator-amount),
      supporter-count: (if (is-eq (get support-count support-record) u0)
        (+ (get supporter-count creator-data) u1)
        (get supporter-count creator-data)
      )
    }))
    
    ;; Update support record
    (map-set listener-support { listener: caller, creator: creator } {
      total-supported: (+ (get total-supported support-record) amount),
      last-support-block: stacks-block-height,
      support-count: (+ (get support-count support-record) u1)
    })
    
    (var-set total-revenue (+ (var-get total-revenue) amount))
    (ok true)
  )
)

;; Record analytics data
(define-public (record-play (creator principal))
  (let
    (
      (analytics (default-to 
        { total-plays: u0, total-downloads: u0, total-shares: u0, engagement-score: u0 }
        (map-get? creator-analytics creator)
      ))
    )
    (asserts! (is-some (map-get? creators creator)) err-not-found)
    (map-set creator-analytics creator (merge analytics {
      total-plays: (+ (get total-plays analytics) u1),
      engagement-score: (+ (get engagement-score analytics) u1)
    }))
    (ok true)
  )
)

(define-public (record-download (creator principal))
  (let
    (
      (analytics (default-to 
        { total-plays: u0, total-downloads: u0, total-shares: u0, engagement-score: u0 }
        (map-get? creator-analytics creator)
      ))
    )
    (asserts! (is-some (map-get? creators creator)) err-not-found)
    (map-set creator-analytics creator (merge analytics {
      total-downloads: (+ (get total-downloads analytics) u1),
      engagement-score: (+ (get engagement-score analytics) u2)
    }))
    (ok true)
  )
)

(define-public (record-share (creator principal))
  (let
    (
      (analytics (default-to 
        { total-plays: u0, total-downloads: u0, total-shares: u0, engagement-score: u0 }
        (map-get? creator-analytics creator)
      ))
    )
    (asserts! (is-some (map-get? creators creator)) err-not-found)
    (map-set creator-analytics creator (merge analytics {
      total-shares: (+ (get total-shares analytics) u1),
      engagement-score: (+ (get engagement-score analytics) u3)
    }))
    (ok true)
  )
)

;; Create governance proposal
(define-public (create-proposal (title (string-ascii 100)) (description (string-utf8 500)))
  (let
    (
      (caller tx-sender)
      (proposal-id (+ (var-get governance-proposal-counter) u1))
    )
    (asserts! (is-some (map-get? creators caller)) err-unauthorized)
    (map-set governance-proposals proposal-id {
      proposer: caller,
      title: title,
      description: description,
      votes-for: u0,
      votes-against: u0,
      status: "active",
      created-block: stacks-block-height
    })
    (var-set governance-proposal-counter proposal-id)
    (ok proposal-id)
  )
)

;; Vote on governance proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? governance-proposals proposal-id) err-not-found))
    )
    (asserts! (is-some (map-get? creators caller)) err-unauthorized)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: caller })) err-already-exists)
    (asserts! (is-eq (get status proposal) "active") err-unauthorized)
    
    (map-set proposal-votes { proposal-id: proposal-id, voter: caller } true)
    
    (if vote-for
      (map-set governance-proposals proposal-id (merge proposal {
        votes-for: (+ (get votes-for proposal) u1)
      }))
      (map-set governance-proposals proposal-id (merge proposal {
        votes-against: (+ (get votes-against proposal) u1)
      }))
    )
    (ok true)
  )
)

;; Send collaboration invite
(define-public (send-collaboration-invite (to-creator principal) (message (string-utf8 200)))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? creators caller)) err-unauthorized)
    (asserts! (is-some (map-get? creators to-creator)) err-not-found)
    (asserts! (is-none (map-get? collaboration-invites { from-creator: caller, to-creator: to-creator })) err-already-exists)
    
    (map-set collaboration-invites { from-creator: caller, to-creator: to-creator } {
      message: message,
      status: "pending",
      created-block: stacks-block-height
    })
    (ok true)
  )
)

;; Accept collaboration invite
(define-public (accept-collaboration (from-creator principal))
  (let
    (
      (caller tx-sender)
      (invite (unwrap! (map-get? collaboration-invites { from-creator: from-creator, to-creator: caller }) err-not-found))
    )
    (asserts! (is-eq (get status invite) "pending") err-unauthorized)
    
    (map-set collaboration-invites { from-creator: from-creator, to-creator: caller } (merge invite {
      status: "accepted"
    }))
    (ok true)
  )
)

;; Verify creator (only contract owner)
(define-public (verify-creator (creator principal))
  (let
    (
      (creator-data (unwrap! (map-get? creators creator) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set creators creator (merge creator-data { is-verified: true }))
    (ok true)
  )
)

;; Update platform fee (only contract owner)
(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u20) err-invalid-percentage)
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-creator-info (creator principal))
  (map-get? creators creator)
)

(define-read-only (get-support-info (listener principal) (creator principal))
  (map-get? listener-support { listener: listener, creator: creator })
)

(define-read-only (get-creator-analytics (creator principal))
  (map-get? creator-analytics creator)
)

(define-read-only (get-proposal-info (proposal-id uint))
  (map-get? governance-proposals proposal-id)
)

(define-read-only (get-collaboration-invite (from-creator principal) (to-creator principal))
  (map-get? collaboration-invites { from-creator: from-creator, to-creator: to-creator })
)

(define-read-only (get-platform-stats)
  {
    total-creators: (var-get total-creators),
    total-revenue: (var-get total-revenue),
    platform-fee: (var-get platform-fee-percentage)
  }
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

;; title: creator-empowerment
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

