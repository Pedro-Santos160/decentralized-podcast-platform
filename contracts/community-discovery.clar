;; Community Discovery Contract
;; Manages community-driven content discovery, engagement, accessibility, and creator development

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-invalid-rating (err u204))
(define-constant err-invalid-input (err u205))

;; Data Variables
(define-data-var total-podcasts uint u0)
(define-data-var total-comments uint u0)
(define-data-var total-ratings uint u0)
(define-data-var recommendation-threshold uint u50)

;; Data Maps
(define-map podcasts
  uint
  {
    creator: principal,
    title: (string-ascii 200),
    description: (string-utf8 500),
    category: (string-ascii 50),
    total-ratings: uint,
    average-rating: uint,
    total-comments: uint,
    community-score: uint,
    created-block: uint,
    has-transcription: bool,
    languages: (list 5 (string-ascii 10))
  }
)

(define-map podcast-ratings
  { podcast-id: uint, rater: principal }
  {
    rating: uint,
    rated-block: uint
  }
)

(define-map podcast-comments
  uint
  {
    podcast-id: uint,
    commenter: principal,
    comment: (string-utf8 500),
    likes: uint,
    created-block: uint
  }
)

(define-map comment-likes
  { comment-id: uint, liker: principal }
  bool
)

(define-map user-recommendations
  principal
  {
    recommended-count: uint,
    last-update-block: uint
  }
)

(define-map category-stats
  (string-ascii 50)
  {
    podcast-count: uint,
    total-engagement: uint
  }
)

(define-map transcription-requests
  uint
  {
    podcast-id: uint,
    requester: principal,
    status: (string-ascii 20),
    created-block: uint
  }
)

(define-map creator-resources
  uint
  {
    title: (string-ascii 100),
    description: (string-utf8 300),
    resource-type: (string-ascii 30),
    creator: principal,
    helpful-count: uint,
    created-block: uint
  }
)

(define-map resource-helpful
  { resource-id: uint, user: principal }
  bool
)

;; Public Functions

;; Register a podcast
(define-public (register-podcast 
    (title (string-ascii 200)) 
    (description (string-utf8 500)) 
    (category (string-ascii 50))
    (languages (list 5 (string-ascii 10))))
  (let
    (
      (podcast-id (+ (var-get total-podcasts) u1))
      (caller tx-sender)
      (cat-stats (default-to 
        { podcast-count: u0, total-engagement: u0 }
        (map-get? category-stats category)
      ))
    )
    (map-set podcasts podcast-id {
      creator: caller,
      title: title,
      description: description,
      category: category,
      total-ratings: u0,
      average-rating: u0,
      total-comments: u0,
      community-score: u0,
      created-block: stacks-block-height,
      has-transcription: false,
      languages: languages
    })
    
    ;; Update category stats
    (map-set category-stats category {
      podcast-count: (+ (get podcast-count cat-stats) u1),
      total-engagement: (get total-engagement cat-stats)
    })
    
    (var-set total-podcasts podcast-id)
    (ok podcast-id)
  )
)

;; Rate a podcast
(define-public (rate-podcast (podcast-id uint) (rating uint))
  (let
    (
      (caller tx-sender)
      (podcast (unwrap! (map-get? podcasts podcast-id) err-not-found))
      (existing-rating (map-get? podcast-ratings { podcast-id: podcast-id, rater: caller }))
    )
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-rating)
    (asserts! (is-none existing-rating) err-already-exists)
    
    ;; Record rating
    (map-set podcast-ratings { podcast-id: podcast-id, rater: caller } {
      rating: rating,
      rated-block: stacks-block-height
    })
    
    ;; Update podcast stats
    (let
      (
        (new-total-ratings (+ (get total-ratings podcast) u1))
        (new-average (/ (+ (* (get average-rating podcast) (get total-ratings podcast)) rating) new-total-ratings))
      )
      (map-set podcasts podcast-id (merge podcast {
        total-ratings: new-total-ratings,
        average-rating: new-average,
        community-score: (+ (get community-score podcast) rating)
      }))
    )
    
    (var-set total-ratings (+ (var-get total-ratings) u1))
    (ok true)
  )
)

;; Add comment to podcast
(define-public (add-comment (podcast-id uint) (comment (string-utf8 500)))
  (let
    (
      (caller tx-sender)
      (podcast (unwrap! (map-get? podcasts podcast-id) err-not-found))
      (comment-id (+ (var-get total-comments) u1))
    )
    (map-set podcast-comments comment-id {
      podcast-id: podcast-id,
      commenter: caller,
      comment: comment,
      likes: u0,
      created-block: stacks-block-height
    })
    
    ;; Update podcast comment count
    (map-set podcasts podcast-id (merge podcast {
      total-comments: (+ (get total-comments podcast) u1),
      community-score: (+ (get community-score podcast) u2)
    }))
    
    (var-set total-comments comment-id)
    (ok comment-id)
  )
)

;; Like a comment
(define-public (like-comment (comment-id uint))
  (let
    (
      (caller tx-sender)
      (comment (unwrap! (map-get? podcast-comments comment-id) err-not-found))
    )
    (asserts! (is-none (map-get? comment-likes { comment-id: comment-id, liker: caller })) err-already-exists)
    
    (map-set comment-likes { comment-id: comment-id, liker: caller } true)
    (map-set podcast-comments comment-id (merge comment {
      likes: (+ (get likes comment) u1)
    }))
    (ok true)
  )
)

;; Request transcription
(define-public (request-transcription (podcast-id uint))
  (let
    (
      (caller tx-sender)
      (podcast (unwrap! (map-get? podcasts podcast-id) err-not-found))
      (request-id podcast-id)
    )
    (asserts! (is-none (map-get? transcription-requests request-id)) err-already-exists)
    
    (map-set transcription-requests request-id {
      podcast-id: podcast-id,
      requester: caller,
      status: "pending",
      created-block: stacks-block-height
    })
    (ok true)
  )
)

;; Mark transcription complete
(define-public (complete-transcription (podcast-id uint))
  (let
    (
      (podcast (unwrap! (map-get? podcasts podcast-id) err-not-found))
      (request (unwrap! (map-get? transcription-requests podcast-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator podcast)) err-unauthorized)
    
    (map-set podcasts podcast-id (merge podcast {
      has-transcription: true
    }))
    
    (map-set transcription-requests podcast-id (merge request {
      status: "completed"
    }))
    (ok true)
  )
)

;; Add creator resource
(define-public (add-creator-resource 
    (title (string-ascii 100)) 
    (description (string-utf8 300)) 
    (resource-type (string-ascii 30)))
  (let
    (
      (caller tx-sender)
      (resource-id (+ (var-get total-podcasts) u1000000))
    )
    (map-set creator-resources resource-id {
      title: title,
      description: description,
      resource-type: resource-type,
      creator: caller,
      helpful-count: u0,
      created-block: stacks-block-height
    })
    (ok resource-id)
  )
)

;; Mark resource as helpful
(define-public (mark-resource-helpful (resource-id uint))
  (let
    (
      (caller tx-sender)
      (resource (unwrap! (map-get? creator-resources resource-id) err-not-found))
    )
    (asserts! (is-none (map-get? resource-helpful { resource-id: resource-id, user: caller })) err-already-exists)
    
    (map-set resource-helpful { resource-id: resource-id, user: caller } true)
    (map-set creator-resources resource-id (merge resource {
      helpful-count: (+ (get helpful-count resource) u1)
    }))
    (ok true)
  )
)

;; Update recommendation threshold (owner only)
(define-public (update-recommendation-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set recommendation-threshold new-threshold)
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-podcast-info (podcast-id uint))
  (map-get? podcasts podcast-id)
)

(define-read-only (get-podcast-rating (podcast-id uint) (rater principal))
  (map-get? podcast-ratings { podcast-id: podcast-id, rater: rater })
)

(define-read-only (get-comment-info (comment-id uint))
  (map-get? podcast-comments comment-id)
)

(define-read-only (get-category-stats (category (string-ascii 50)))
  (map-get? category-stats category)
)

(define-read-only (get-transcription-request (podcast-id uint))
  (map-get? transcription-requests podcast-id)
)

(define-read-only (get-creator-resource (resource-id uint))
  (map-get? creator-resources resource-id)
)

(define-read-only (get-platform-stats)
  {
    total-podcasts: (var-get total-podcasts),
    total-comments: (var-get total-comments),
    total-ratings: (var-get total-ratings),
    recommendation-threshold: (var-get recommendation-threshold)
  }
)

(define-read-only (has-liked-comment (comment-id uint) (liker principal))
  (is-some (map-get? comment-likes { comment-id: comment-id, liker: liker }))
)

(define-read-only (is-podcast-recommended (podcast-id uint))
  (match (map-get? podcasts podcast-id)
    podcast (>= (get community-score podcast) (var-get recommendation-threshold))
    false
  )
)

;; title: community-discovery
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

