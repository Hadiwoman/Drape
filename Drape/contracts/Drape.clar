;; Drape - Professional Network with Skills-as-Collateral DeFi Protocol
;; A LinkedIn-like platform enabling skill verification, endorsements, and novel DeFi use cases

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PROFILE-EXISTS (err u101))
(define-constant ERR-PROFILE-NOT-FOUND (err u102))
(define-constant ERR-SKILL-NOT-FOUND (err u103))
(define-constant ERR-ALREADY-ENDORSED (err u104))
(define-constant ERR-INSUFFICIENT-REPUTATION (err u105))
(define-constant ERR-LOAN-NOT-FOUND (err u106))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u107))
(define-constant ERR-LOAN-NOT-ACTIVE (err u108))
(define-constant ERR-INVALID-AMOUNT (err u109))
(define-constant ERR-PAYMENT-OVERDUE (err u110))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Constants
(define-constant MAX-SKILL-NAME-LENGTH u50)
(define-constant MIN-ENDORSEMENTS-FOR-LENDING u3)
(define-constant BASE-REPUTATION-SCORE u100)
(define-constant ENDORSEMENT-REWARD u10)
(define-constant SKILL-VERIFICATION-FEE u1000000) ;; 1 STX in microSTX
(define-constant MAX-LOAN-DURATION u8760) ;; 1 year in hours

;; Data variables
(define-data-var next-profile-id uint u1)
(define-data-var next-skill-id uint u1)
(define-data-var next-loan-id uint u1)
(define-data-var protocol-fee-rate uint u250) ;; 2.5% in basis points

;; Profile structure
(define-map user-profiles
  uint ;; profile-id
  {
    owner: principal,
    name: (string-ascii 100),
    bio: (string-ascii 500),
    reputation-score: uint,
    total-endorsements: uint,
    verified: bool,
    created-at: uint
  }
)

;; Skill definitions
(define-map skills
  uint ;; skill-id
  {
    name: (string-ascii 50),
    category: (string-ascii 30),
    creator: principal,
    total-endorsements: uint,
    verification-required: bool
  }
)

;; User skills mapping
(define-map user-skills
  { profile-id: uint, skill-id: uint }
  {
    proficiency-level: uint, ;; 1-5 scale
    endorsement-count: uint,
    verified: bool,
    self-attested: bool
  }
)

;; Endorsements tracking
(define-map endorsements
  { endorser-id: uint, profile-id: uint, skill-id: uint }
  {
    timestamp: uint,
    weight: uint, ;; Based on endorser's reputation
    message: (optional (string-ascii 200))
  }
)

;; Skills-as-Collateral Loan System
(define-map skill-loans
  uint ;; loan-id
  {
    borrower: principal,
    lender: principal,
    amount: uint,
    interest-rate: uint, ;; Basis points
    duration: uint, ;; Hours
    collateral-skills: (list 10 uint), ;; Skill IDs used as collateral
    collateral-value: uint,
    status: (string-ascii 20), ;; "active", "repaid", "defaulted"
    created-at: uint,
    due-date: uint,
    repaid-amount: uint
  }
)

;; Principal to profile ID mapping
(define-map principal-to-profile principal uint)

;; Skill name to ID mapping for uniqueness
(define-map skill-names (string-ascii 50) uint)

;; Reputation staking pool
(define-map reputation-stakes
  { staker: principal, skill-id: uint }
  {
    amount: uint,
    locked-until: uint,
    multiplier: uint
  }
)

;; === UTILITY FUNCTIONS ===

;; Get profile by principal
(define-read-only (get-profile-by-principal (user principal))
  (match (map-get? principal-to-profile user)
    profile-id (map-get? user-profiles profile-id)
    none
  )
)

;; Calculate skill collateral value
(define-private (calculate-skill-collateral-value (skill-id uint))
  (let (
    (skill-data (unwrap! (map-get? skills skill-id) u0))
    (base-value (* (get total-endorsements skill-data) u100000)) ;; 0.1 STX per endorsement
    (verification-multiplier (if (get verification-required skill-data) u150 u100))
  )
    (/ (* base-value verification-multiplier) u100)
  )
)

;; Calculate user's total collateral value
(define-private (calculate-user-collateral (profile-id uint))
  (fold + 
    (map calculate-user-skill-value 
      (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10)) ;; Simplified: check first 10 skills
    u0
  )
)

(define-private (calculate-user-skill-value (skill-id uint))
  (match (map-get? user-skills { profile-id: u1, skill-id: skill-id })
    user-skill (if (> (get endorsement-count user-skill) u0)
                  (* (get endorsement-count user-skill) 
                     (get proficiency-level user-skill)
                     u50000) ;; Base value per endorsement-level combo
                  u0)
    u0
  )
)

;; === CORE FUNCTIONS ===

;; Create user profile
(define-public (create-profile (name (string-ascii 100)) (bio (string-ascii 500)))
  (let (
    (profile-id (var-get next-profile-id))
    (caller tx-sender)
  )
    (asserts! (is-none (map-get? principal-to-profile caller)) ERR-PROFILE-EXISTS)
    
    (map-set user-profiles profile-id
      {
        owner: caller,
        name: name,
        bio: bio,
        reputation-score: BASE-REPUTATION-SCORE,
        total-endorsements: u0,
        verified: false,
        created-at: stacks-block-height
      }
    )
    
    (map-set principal-to-profile caller profile-id)
    (var-set next-profile-id (+ profile-id u1))
    
    (ok profile-id)
  )
)

;; Create new skill
(define-public (create-skill 
  (name (string-ascii 50)) 
  (category (string-ascii 30))
  (verification-required bool)
)
  (let (
    (skill-id (var-get next-skill-id))
    (caller tx-sender)
  )
    (asserts! (<= (len name) MAX-SKILL-NAME-LENGTH) ERR-INVALID-AMOUNT)
    (asserts! (is-none (map-get? skill-names name)) ERR-SKILL-NOT-FOUND)
    
    (map-set skills skill-id
      {
        name: name,
        category: category,
        creator: caller,
        total-endorsements: u0,
        verification-required: verification-required
      }
    )
    
    (map-set skill-names name skill-id)
    (var-set next-skill-id (+ skill-id u1))
    
    (ok skill-id)
  )
)

;; Add skill to user profile
(define-public (add-user-skill 
  (skill-id uint) 
  (proficiency-level uint)
  (self-attested bool)
)
  (let (
    (caller tx-sender)
    (profile-id (unwrap! (map-get? principal-to-profile caller) ERR-PROFILE-NOT-FOUND))
    (skill (unwrap! (map-get? skills skill-id) ERR-SKILL-NOT-FOUND))
  )
    (asserts! (and (>= proficiency-level u1) (<= proficiency-level u5)) ERR-INVALID-AMOUNT)
    
    ;; Pay verification fee if skill requires verification and not self-attested
    (if (and (get verification-required skill) (not self-attested))
      (try! (stx-transfer? SKILL-VERIFICATION-FEE caller CONTRACT-OWNER))
      true
    )
    
    (map-set user-skills 
      { profile-id: profile-id, skill-id: skill-id }
      {
        proficiency-level: proficiency-level,
        endorsement-count: u0,
        verified: (and (get verification-required skill) (not self-attested)),
        self-attested: self-attested
      }
    )
    
    (ok true)
  )
)

;; Endorse a user's skill
(define-public (endorse-skill 
  (target-profile-id uint) 
  (skill-id uint) 
  (message (optional (string-ascii 200)))
)
  (let (
    (caller tx-sender)
    (endorser-profile-id (unwrap! (map-get? principal-to-profile caller) ERR-PROFILE-NOT-FOUND))
    (endorser-profile (unwrap! (map-get? user-profiles endorser-profile-id) ERR-PROFILE-NOT-FOUND))
    (target-profile (unwrap! (map-get? user-profiles target-profile-id) ERR-PROFILE-NOT-FOUND))
    (user-skill (unwrap! (map-get? user-skills { profile-id: target-profile-id, skill-id: skill-id }) ERR-SKILL-NOT-FOUND))
    (endorsement-key { endorser-id: endorser-profile-id, profile-id: target-profile-id, skill-id: skill-id })
    (weight (/ (get reputation-score endorser-profile) u100))
  )
    ;; Check if already endorsed
    (asserts! (is-none (map-get? endorsements endorsement-key)) ERR-ALREADY-ENDORSED)
    
    ;; Minimum reputation required to endorse
    (asserts! (>= (get reputation-score endorser-profile) u50) ERR-INSUFFICIENT-REPUTATION)
    
    ;; Record endorsement
    (map-set endorsements endorsement-key
      {
        timestamp: stacks-block-height,
        weight: weight,
        message: message
      }
    )
    
    ;; Update user skill endorsement count
    (map-set user-skills 
      { profile-id: target-profile-id, skill-id: skill-id }
      (merge user-skill { endorsement-count: (+ (get endorsement-count user-skill) u1) })
    )
    
    ;; Update skill total endorsements
    (let ((skill (unwrap! (map-get? skills skill-id) ERR-SKILL-NOT-FOUND)))
      (map-set skills skill-id
        (merge skill { total-endorsements: (+ (get total-endorsements skill) u1) })
      )
    )
    
    ;; Update target user reputation
    (map-set user-profiles target-profile-id
      (merge target-profile 
        { 
          reputation-score: (+ (get reputation-score target-profile) ENDORSEMENT-REWARD),
          total-endorsements: (+ (get total-endorsements target-profile) u1)
        }
      )
    )
    
    ;; Reward endorser with smaller reputation boost
    (map-set user-profiles endorser-profile-id
      (merge endorser-profile 
        { reputation-score: (+ (get reputation-score endorser-profile) (/ ENDORSEMENT-REWARD u2)) }
      )
    )
    
    (ok true)
  )
)

;; === SKILLS-AS-COLLATERAL DEFI FUNCTIONS ===

;; Request a skill-backed loan
(define-public (request-skill-loan 
  (amount uint) 
  (interest-rate uint) 
  (duration uint)
  (collateral-skills (list 10 uint))
)
  (let (
    (caller tx-sender)
    (profile-id (unwrap! (map-get? principal-to-profile caller) ERR-PROFILE-NOT-FOUND))
    (profile (unwrap! (map-get? user-profiles profile-id) ERR-PROFILE-NOT-FOUND))
    (loan-id (var-get next-loan-id))
    (collateral-value (calculate-user-collateral profile-id))
    (required-collateral (* amount u150)) ;; 150% collateralization ratio
  )
    ;; Validation checks
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= duration MAX-LOAN-DURATION) ERR-INVALID-AMOUNT)
    (asserts! (>= (get total-endorsements profile) MIN-ENDORSEMENTS-FOR-LENDING) ERR-INSUFFICIENT-REPUTATION)
    (asserts! (>= collateral-value required-collateral) ERR-INSUFFICIENT-COLLATERAL)
    
    ;; Create loan request
    (map-set skill-loans loan-id
      {
        borrower: caller,
        lender: CONTRACT-OWNER, ;; Simplified: contract acts as lender
        amount: amount,
        interest-rate: interest-rate,
        duration: duration,
        collateral-skills: collateral-skills,
        collateral-value: collateral-value,
        status: "active",
        created-at: stacks-block-height,
        due-date: (+ stacks-block-height duration),
        repaid-amount: u0
      }
    )
    
    ;; Transfer loan amount to borrower
    (try! (as-contract (stx-transfer? amount tx-sender caller)))
    
    (var-set next-loan-id (+ loan-id u1))
    (ok loan-id)
  )
)

;; Repay skill-backed loan
(define-public (repay-loan (loan-id uint) (amount uint))
  (let (
    (caller tx-sender)
    (loan (unwrap! (map-get? skill-loans loan-id) ERR-LOAN-NOT-FOUND))
  )
    ;; Validation
    (asserts! (is-eq caller (get borrower loan)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status loan) "active") ERR-LOAN-NOT-ACTIVE)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; Calculate total amount due (principal + interest)
    (let (
      (interest-amount (/ (* (get amount loan) (get interest-rate loan)) u10000))
      (total-due (+ (get amount loan) interest-amount))
      (new-repaid (+ (get repaid-amount loan) amount))
    )
      ;; Transfer repayment
      (try! (stx-transfer? amount caller (as-contract tx-sender)))
      
      ;; Update loan status
      (if (>= new-repaid total-due)
        (map-set skill-loans loan-id
          (merge loan { 
            repaid-amount: new-repaid,
            status: "repaid"
          })
        )
        (map-set skill-loans loan-id
          (merge loan { repaid-amount: new-repaid })
        )
      )
      
      (ok new-repaid)
    )
  )
)

;; Stake reputation for skill validation
(define-public (stake-reputation-for-skill 
  (skill-id uint) 
  (amount uint) 
  (lock-duration uint)
)
  (let (
    (caller tx-sender)
    (profile-id (unwrap! (map-get? principal-to-profile caller) ERR-PROFILE-NOT-FOUND))
    (profile (unwrap! (map-get? user-profiles profile-id) ERR-PROFILE-NOT-FOUND))
    (stake-key { staker: caller, skill-id: skill-id })
  )
    ;; Validation
    (asserts! (>= (get reputation-score profile) amount) ERR-INSUFFICIENT-REPUTATION)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; Create or update stake
    (map-set reputation-stakes stake-key
      {
        amount: amount,
        locked-until: (+ stacks-block-height lock-duration),
        multiplier: (if (> lock-duration u1000) u150 u100) ;; Bonus for longer locks
      }
    )
    
    ;; Reduce available reputation
    (map-set user-profiles profile-id
      (merge profile { reputation-score: (- (get reputation-score profile) amount) })
    )
    
    (ok true)
  )
)

;; === READ-ONLY FUNCTIONS ===

(define-read-only (get-profile (profile-id uint))
  (map-get? user-profiles profile-id)
)

(define-read-only (get-skill (skill-id uint))
  (map-get? skills skill-id)
)

(define-read-only (get-user-skill (profile-id uint) (skill-id uint))
  (map-get? user-skills { profile-id: profile-id, skill-id: skill-id })
)

(define-read-only (get-endorsement (endorser-id uint) (profile-id uint) (skill-id uint))
  (map-get? endorsements { endorser-id: endorser-id, profile-id: profile-id, skill-id: skill-id })
)

(define-read-only (get-loan (loan-id uint))
  (map-get? skill-loans loan-id)
)

(define-read-only (get-reputation-stake (staker principal) (skill-id uint))
  (map-get? reputation-stakes { staker: staker, skill-id: skill-id })
)

(define-read-only (calculate-loan-eligibility (profile-id uint))
  (let (
    (profile (unwrap! (map-get? user-profiles profile-id) (err "Profile not found")))
    (collateral-value (calculate-user-collateral profile-id))
    (max-loan-amount (/ (* collateral-value u100) u150)) ;; 66.67% of collateral value
  )
    (ok {
      eligible: (>= (get total-endorsements profile) MIN-ENDORSEMENTS-FOR-LENDING),
      max-loan-amount: max-loan-amount,
      collateral-value: collateral-value,
      reputation-score: (get reputation-score profile)
    })
  )
)

;; === ADMIN FUNCTIONS ===

(define-public (update-protocol-fee (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set protocol-fee-rate new-rate)
    (ok true)
  )
)

(define-public (verify-user-profile (profile-id uint))
  (let (
    (profile (unwrap! (map-get? user-profiles profile-id) ERR-PROFILE-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set user-profiles profile-id
      (merge profile { verified: true })
    )
    
    (ok true)
  )
)