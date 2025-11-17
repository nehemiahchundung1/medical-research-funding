;; Medical Research Funding Platform
;; A smart contract for managing milestone-based research funding from DAOs

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u101))
(define-constant ERR_PROPOSAL_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_MILESTONE (err u103))
(define-constant ERR_MILESTONE_NOT_FOUND (err u104))
(define-constant ERR_INSUFFICIENT_FUNDS (err u105))
(define-constant ERR_ALREADY_VOTED (err u106))
(define-constant ERR_VOTING_CLOSED (err u107))
(define-constant ERR_PROPOSAL_NOT_APPROVED (err u108))
(define-constant ERR_MILESTONE_ALREADY_COMPLETED (err u109))
(define-constant ERR_MILESTONE_NOT_COMPLETED (err u110))
(define-constant ERR_INVALID_AMOUNT (err u111))
(define-constant ERR_DAO_NOT_FOUND (err u112))
(define-constant ERR_NOT_VERIFIER (err u113))
(define-constant ERR_ALREADY_FUNDED (err u114))
(define-constant ERR_INVALID_STATUS (err u115))

;; Proposal Status
(define-constant STATUS_PENDING u0)
(define-constant STATUS_APPROVED u1)
(define-constant STATUS_REJECTED u2)
(define-constant STATUS_ACTIVE u3)
(define-constant STATUS_COMPLETED u4)
(define-constant STATUS_CANCELLED u5)

;; Milestone Status
(define-constant MILESTONE_PENDING u0)
(define-constant MILESTONE_IN_PROGRESS u1)
(define-constant MILESTONE_SUBMITTED u2)
(define-constant MILESTONE_VERIFIED u3)
(define-constant MILESTONE_PAID u4)
(define-constant MILESTONE_REJECTED u5)

;; Data Variables
(define-data-var proposal-nonce uint u0)
(define-data-var dao-nonce uint u0)
(define-data-var milestone-nonce uint u0)
(define-data-var voting-period uint u1440) ;; ~10 days in blocks

;; Data Maps

;; DAO Registry
(define-map daos
  uint
  {
    dao-admin: principal,
    dao-name: (string-ascii 50),
    treasury-balance: uint,
    total-funded: uint,
    active-proposals: uint,
    is-active: bool
  }
)

;; Research Proposals
(define-map proposals
  uint
  {
    researcher: principal,
    dao-id: uint,
    title: (string-ascii 100),
    description: (string-utf8 500),
    total-funding: uint,
    funded-amount: uint,
    milestone-count: uint,
    completed-milestones: uint,
    status: uint,
    created-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint
  }
)

;; Milestones for each proposal
(define-map milestones
  { proposal-id: uint, milestone-id: uint }
  {
    title: (string-ascii 100),
    description: (string-utf8 300),
    funding-amount: uint,
    status: uint,
    verifier: (optional principal),
    submitted-at: (optional uint),
    verified-at: (optional uint),
    paid-at: (optional uint),
    verification-notes: (optional (string-utf8 200))
  }
)

;; Voting records
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,
    voting-power: uint,
    voted-at: uint
  }
)

;; DAO Members and their voting power
(define-map dao-members
  { dao-id: uint, member: principal }
  {
    voting-power: uint,
    joined-at: uint,
    is-active: bool
  }
)

;; Researcher profiles
(define-map researchers
  principal
  {
    total-proposals: uint,
    completed-projects: uint,
    total-received: uint,
    reputation-score: uint
  }
)

;; Payment history
(define-map payments
  { proposal-id: uint, milestone-id: uint }
  {
    amount: uint,
    recipient: principal,
    paid-at: uint,
    transaction-id: uint
  }
)

;; Read-only functions

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-milestone (proposal-id uint) (milestone-id uint))
  (map-get? milestones { proposal-id: proposal-id, milestone-id: milestone-id })
)

(define-read-only (get-dao (dao-id uint))
  (map-get? daos dao-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-dao-member (dao-id uint) (member principal))
  (map-get? dao-members { dao-id: dao-id, member: member })
)

(define-read-only (get-researcher (researcher principal))
  (map-get? researchers researcher)
)

(define-read-only (get-payment (proposal-id uint) (milestone-id uint))
  (map-get? payments { proposal-id: proposal-id, milestone-id: milestone-id })
)

(define-read-only (get-proposal-nonce)
  (var-get proposal-nonce)
)

(define-read-only (get-dao-nonce)
  (var-get dao-nonce)
)

(define-read-only (get-voting-period)
  (var-get voting-period)
)

(define-read-only (is-voting-active (proposal-id uint))
  (match (get-proposal proposal-id)
    proposal (< stacks-block-height (get voting-ends-at proposal))
    false
  )
)

(define-read-only (calculate-vote-result (proposal-id uint))
  (match (get-proposal proposal-id)
    proposal 
      (let
        (
          (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
        )
        (if (> total-votes u0)
          (> (get votes-for proposal) (get votes-against proposal))
          false
        )
      )
    false
  )
)

;; Public functions

;; DAO Management
(define-public (register-dao (dao-name (string-ascii 50)))
  (let
    (
      (new-dao-id (+ (var-get dao-nonce) u1))
    )
    (map-set daos new-dao-id
      {
        dao-admin: tx-sender,
        dao-name: dao-name,
        treasury-balance: u0,
        total-funded: u0,
        active-proposals: u0,
        is-active: true
      }
    )
    (var-set dao-nonce new-dao-id)
    (ok new-dao-id)
  )
)

(define-public (add-dao-member (dao-id uint) (member principal) (voting-power uint))
  (let
    (
      (dao (unwrap! (get-dao dao-id) ERR_DAO_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get dao-admin dao)) ERR_UNAUTHORIZED)
    (ok (map-set dao-members { dao-id: dao-id, member: member }
      {
        voting-power: voting-power,
        joined-at: stacks-block-height,
        is-active: true
      }
    ))
  )
)

(define-public (fund-dao-treasury (dao-id uint) (amount uint))
  (let
    (
      (dao (unwrap! (get-dao dao-id) ERR_DAO_NOT_FOUND))
    )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (ok (map-set daos dao-id
      (merge dao { treasury-balance: (+ (get treasury-balance dao) amount) })
    ))
  )
)

;; Proposal Management
(define-public (submit-proposal 
  (dao-id uint)
  (title (string-ascii 100))
  (description (string-utf8 500))
  (total-funding uint)
  (milestone-count uint)
)
  (let
    (
      (new-proposal-id (+ (var-get proposal-nonce) u1))
      (dao (unwrap! (get-dao dao-id) ERR_DAO_NOT_FOUND))
      (researcher-data (default-to 
        { total-proposals: u0, completed-projects: u0, total-received: u0, reputation-score: u0 }
        (get-researcher tx-sender)
      ))
    )
    (asserts! (> total-funding u0) ERR_INVALID_AMOUNT)
    (asserts! (> milestone-count u0) ERR_INVALID_MILESTONE)
    
    (map-set proposals new-proposal-id
      {
        researcher: tx-sender,
        dao-id: dao-id,
        title: title,
        description: description,
        total-funding: total-funding,
        funded-amount: u0,
        milestone-count: milestone-count,
        completed-milestones: u0,
        status: STATUS_PENDING,
        created-at: stacks-block-height,
        voting-ends-at: (+ stacks-block-height (var-get voting-period)),
        votes-for: u0,
        votes-against: u0
      }
    )
    
    (map-set researchers tx-sender
      (merge researcher-data { total-proposals: (+ (get total-proposals researcher-data) u1) })
    )
    
    (var-set proposal-nonce new-proposal-id)
    (ok new-proposal-id)
  )
)

(define-public (add-milestone
  (proposal-id uint)
  (milestone-id uint)
  (title (string-ascii 100))
  (description (string-utf8 300))
  (funding-amount uint)
)
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get researcher proposal)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS_PENDING) ERR_INVALID_STATUS)
    (asserts! (> funding-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= milestone-id (get milestone-count proposal)) ERR_INVALID_MILESTONE)
    
    (ok (map-set milestones { proposal-id: proposal-id, milestone-id: milestone-id }
      {
        title: title,
        description: description,
        funding-amount: funding-amount,
        status: MILESTONE_PENDING,
        verifier: none,
        submitted-at: none,
        verified-at: none,
        paid-at: none,
        verification-notes: none
      }
    ))
  )
)

;; Voting
(define-public (cast-vote (proposal-id uint) (vote-for bool))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (member-data (unwrap! (get-dao-member (get dao-id proposal) tx-sender) ERR_UNAUTHORIZED))
      (existing-vote (get-vote proposal-id tx-sender))
      (new-votes-for (if vote-for (+ (get votes-for proposal) (get voting-power member-data)) (get votes-for proposal)))
      (new-votes-against (if vote-for (get votes-against proposal) (+ (get votes-against proposal) (get voting-power member-data))))
    )
    (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
    (asserts! (is-voting-active proposal-id) ERR_VOTING_CLOSED)
    (asserts! (get is-active member-data) ERR_UNAUTHORIZED)
    
    (map-set votes { proposal-id: proposal-id, voter: tx-sender }
      {
        vote: vote-for,
        voting-power: (get voting-power member-data),
        voted-at: stacks-block-height
      }
    )
    
    (map-set proposals proposal-id
      (merge proposal 
        { 
          votes-for: new-votes-for,
          votes-against: new-votes-against
        }
      )
    )
    (ok true)
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (dao (unwrap! (get-dao (get dao-id proposal)) ERR_DAO_NOT_FOUND))
      (vote-passed (calculate-vote-result proposal-id))
    )
    (asserts! (not (is-voting-active proposal-id)) ERR_VOTING_CLOSED)
    (asserts! (is-eq (get status proposal) STATUS_PENDING) ERR_INVALID_STATUS)
    
    (if vote-passed
      (begin
        (asserts! (>= (get treasury-balance dao) (get total-funding proposal)) ERR_INSUFFICIENT_FUNDS)
        (map-set proposals proposal-id (merge proposal { status: STATUS_APPROVED }))
        (map-set daos (get dao-id proposal)
          (merge dao 
            { 
              treasury-balance: (- (get treasury-balance dao) (get total-funding proposal)),
              active-proposals: (+ (get active-proposals dao) u1)
            }
          )
        )
        (ok STATUS_APPROVED)
      )
      (begin
        (map-set proposals proposal-id (merge proposal { status: STATUS_REJECTED }))
        (ok STATUS_REJECTED)
      )
    )
  )
)

;; Milestone Management
(define-public (assign-verifier (proposal-id uint) (milestone-id uint) (verifier principal))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (dao (unwrap! (get-dao (get dao-id proposal)) ERR_DAO_NOT_FOUND))
      (milestone (unwrap! (get-milestone proposal-id milestone-id) ERR_MILESTONE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get dao-admin dao)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS_APPROVED) ERR_PROPOSAL_NOT_APPROVED)
    
    (ok (map-set milestones { proposal-id: proposal-id, milestone-id: milestone-id }
      (merge milestone { verifier: (some verifier) })
    ))
  )
)

(define-public (submit-milestone (proposal-id uint) (milestone-id uint))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (milestone (unwrap! (get-milestone proposal-id milestone-id) ERR_MILESTONE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get researcher proposal)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status milestone) MILESTONE_PENDING) ERR_INVALID_STATUS)
    
    (ok (map-set milestones { proposal-id: proposal-id, milestone-id: milestone-id }
      (merge milestone 
        { 
          status: MILESTONE_SUBMITTED,
          submitted-at: (some stacks-block-height)
        }
      )
    ))
  )
)

(define-public (verify-milestone 
  (proposal-id uint) 
  (milestone-id uint) 
  (approved bool)
  (notes (string-utf8 200))
)
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (milestone (unwrap! (get-milestone proposal-id milestone-id) ERR_MILESTONE_NOT_FOUND))
      (verifier (unwrap! (get verifier milestone) ERR_NOT_VERIFIER))
    )
    (asserts! (is-eq tx-sender verifier) ERR_NOT_VERIFIER)
    (asserts! (is-eq (get status milestone) MILESTONE_SUBMITTED) ERR_INVALID_STATUS)
    
    (ok (map-set milestones { proposal-id: proposal-id, milestone-id: milestone-id }
      (merge milestone 
        { 
          status: (if approved MILESTONE_VERIFIED MILESTONE_REJECTED),
          verified-at: (some stacks-block-height),
          verification-notes: (some notes)
        }
      )
    ))
  )
)

(define-public (release-payment (proposal-id uint) (milestone-id uint))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (dao (unwrap! (get-dao (get dao-id proposal)) ERR_DAO_NOT_FOUND))
      (milestone (unwrap! (get-milestone proposal-id milestone-id) ERR_MILESTONE_NOT_FOUND))
      (payment-amount (get funding-amount milestone))
    )
    (asserts! (is-eq tx-sender (get dao-admin dao)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status milestone) MILESTONE_VERIFIED) ERR_MILESTONE_NOT_COMPLETED)
    
    (try! (as-contract (stx-transfer? payment-amount tx-sender (get researcher proposal))))
    
    (map-set milestones { proposal-id: proposal-id, milestone-id: milestone-id }
      (merge milestone 
        { 
          status: MILESTONE_PAID,
          paid-at: (some stacks-block-height)
        }
      )
    )
    
    (map-set proposals proposal-id
      (merge proposal 
        { 
          funded-amount: (+ (get funded-amount proposal) payment-amount),
          completed-milestones: (+ (get completed-milestones proposal) u1)
        }
      )
    )
    
    (map-set payments { proposal-id: proposal-id, milestone-id: milestone-id }
      {
        amount: payment-amount,
        recipient: (get researcher proposal),
        paid-at: stacks-block-height,
        transaction-id: milestone-id
      }
    )
    
    (let
      (
        (researcher-data (unwrap! (get-researcher (get researcher proposal)) ERR_UNAUTHORIZED))
      )
      (map-set researchers (get researcher proposal)
        (merge researcher-data 
          { 
            total-received: (+ (get total-received researcher-data) payment-amount),
            reputation-score: (+ (get reputation-score researcher-data) u10)
          }
        )
      )
    )
    
    (if (is-eq (get completed-milestones proposal) (get milestone-count proposal))
      (begin
        (map-set proposals proposal-id (merge proposal { status: STATUS_COMPLETED }))
        (let
          (
            (researcher-data (unwrap! (get-researcher (get researcher proposal)) ERR_UNAUTHORIZED))
          )
          (map-set researchers (get researcher proposal)
            (merge researcher-data { completed-projects: (+ (get completed-projects researcher-data) u1) })
          )
        )
        (ok true)
      )
      (ok true)
    )
  )
)

(define-public (cancel-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (dao (unwrap! (get-dao (get dao-id proposal)) ERR_DAO_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get dao-admin dao)) ERR_UNAUTHORIZED)
    (asserts! (or 
      (is-eq (get status proposal) STATUS_PENDING)
      (is-eq (get status proposal) STATUS_APPROVED)
    ) ERR_INVALID_STATUS)
    
    (map-set proposals proposal-id (merge proposal { status: STATUS_CANCELLED }))
    
    (if (is-eq (get status proposal) STATUS_APPROVED)
      (begin
        (map-set daos (get dao-id proposal)
          (merge dao 
            { 
              treasury-balance: (+ (get treasury-balance dao) (- (get total-funding proposal) (get funded-amount proposal))),
              active-proposals: (- (get active-proposals dao) u1)
            }
          )
        )
        (ok true)
      )
      (ok true)
    )
  )
)

;; title: research-funding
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

