;; title: MetroPulse
;; version: 1.0.0
;; summary: Tracks global urbanization momentum and smart-city infrastructure buildout
;; description: MetroPulse enables users to open synthetic positions on city urbanization
;;   indexes. Each city has an urbanization score and infrastructure score that are
;;   updated by an oracle. Users stake STX to open long/short positions and settle
;;   based on score changes.

;; =====================
;; Constants
;; =====================

;; Contract deployer is the initial admin
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_CITY_NOT_FOUND (err u1001))
(define-constant ERR_CITY_ALREADY_EXISTS (err u1002))
(define-constant ERR_POSITION_NOT_FOUND (err u1003))
(define-constant ERR_INVALID_AMOUNT (err u1004))
(define-constant ERR_POSITION_ALREADY_SETTLED (err u1005))
(define-constant ERR_INVALID_DIRECTION (err u1006))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1007))
(define-constant ERR_CITY_INACTIVE (err u1008))
(define-constant ERR_SELF_SETTLE (err u1009))
(define-constant ERR_INVALID_SCORE (err u1010))

;; Position directions
(define-constant DIRECTION_LONG u1)
(define-constant DIRECTION_SHORT u2)

;; Basis points denominator (100.00%)
(define-constant BPS_DENOMINATOR u10000)

;; Maximum leverage multiplier (3x in basis points)
(define-constant MAX_LEVERAGE u30000)

;; Minimum stake amount in microSTX (1 STX)
(define-constant MIN_STAKE u1000000)

;; Maximum score value
(define-constant MAX_SCORE u10000)

;; =====================
;; Data Variables
;; =====================

;; Oracle address - can be updated by admin
(define-data-var oracle-address principal CONTRACT_OWNER)

;; Global position counter
(define-data-var next-position-id uint u1)

;; Total cities registered
(define-data-var total-cities uint u0)

;; Platform fee in basis points (1% = 100 bps)
(define-data-var platform-fee-bps uint u100)

;; Accumulated protocol fees
(define-data-var protocol-fees uint u0)

;; Contract pause flag
(define-data-var is-paused bool false)

;; =====================
;; Data Maps
;; =====================

;; City index data keyed by city-id
(define-map cities
  { city-id: uint }
  {
    name: (string-ascii 64),
    urbanization-score: uint,
    infrastructure-score: uint,
    composite-index: uint,
    last-updated: uint,
    is-active: bool,
    total-positions: uint
  }
)

;; City name to id lookup
(define-map city-name-to-id
  { name: (string-ascii 64) }
  { city-id: uint }
)

;; Synthetic positions
(define-map positions
  { position-id: uint }
  {
    owner: principal,
    city-id: uint,
    direction: uint,
    stake-amount: uint,
    leverage-bps: uint,
    entry-index: uint,
    is-settled: bool,
    settled-pnl: int,
    opened-at: uint
  }
)

;; Track position count per user
(define-map user-position-count
  { user: principal }
  { count: uint }
)

;; =====================
;; Private Functions
;; =====================

;; Check if caller is admin
(define-private (is-admin)
  (is-eq tx-sender CONTRACT_OWNER)
)

;; Check if caller is oracle
(define-private (is-oracle)
  (is-eq tx-sender (var-get oracle-address))
)

;; Compute composite index from urbanization and infrastructure scores
;; Weighted: 60% urbanization + 40% infrastructure
(define-private (compute-composite (urbanization uint) (infrastructure uint))
  (/ (+ (* urbanization u60) (* infrastructure u40)) u100)
)

;; Calculate absolute difference between two uints
(define-private (abs-diff (a uint) (b uint))
  (if (>= a b) (- a b) (- b a))
)

;; Calculate PnL for a position
(define-private (calculate-pnl
    (stake uint)
    (leverage-bps uint)
    (entry-index uint)
    (exit-index uint)
    (direction uint))
  (let (
    (index-diff (abs-diff exit-index entry-index))
    (is-gain (if (is-eq direction DIRECTION_LONG)
                 (> exit-index entry-index)
                 (< exit-index entry-index)))
    (raw-change (/ (* (* stake leverage-bps) index-diff) (* BPS_DENOMINATOR (if (> entry-index u0) entry-index u1))))
    (fee (/ (* raw-change (var-get platform-fee-bps)) BPS_DENOMINATOR))
    (net-change (if (> raw-change fee) (- raw-change fee) u0))
  )
    (begin
      (var-set protocol-fees (+ (var-get protocol-fees) fee))
      (if is-gain
        (to-int net-change)
        (* (to-int net-change) (- 0 1))
      )
    )
  )
)

;; =====================
;; Public Functions
;; =====================

;; Register a new city index
(define-public (register-city (name (string-ascii 64)) (initial-urban-score uint) (initial-infra-score uint))
  (let (
    (city-id (+ (var-get total-cities) u1))
    (composite (compute-composite initial-urban-score initial-infra-score))
  )
    (asserts! (is-admin) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? city-name-to-id { name: name })) ERR_CITY_ALREADY_EXISTS)
    (asserts! (and (<= initial-urban-score MAX_SCORE) (<= initial-infra-score MAX_SCORE)) ERR_INVALID_SCORE)
    (map-set cities { city-id: city-id }
      {
        name: name,
        urbanization-score: initial-urban-score,
        infrastructure-score: initial-infra-score,
        composite-index: composite,
        last-updated: stacks-block-height,
        is-active: true,
        total-positions: u0
      }
    )
    (map-set city-name-to-id { name: name } { city-id: city-id })
    (var-set total-cities city-id)
    (ok city-id)
  )
)

;; Update city scores (oracle only)
(define-public (update-city-scores (city-id uint) (new-urban-score uint) (new-infra-score uint))
  (let (
    (city (unwrap! (map-get? cities { city-id: city-id }) ERR_CITY_NOT_FOUND))
    (composite (compute-composite new-urban-score new-infra-score))
  )
    (asserts! (is-oracle) ERR_UNAUTHORIZED)
    (asserts! (get is-active city) ERR_CITY_INACTIVE)
    (asserts! (and (<= new-urban-score MAX_SCORE) (<= new-infra-score MAX_SCORE)) ERR_INVALID_SCORE)
    (map-set cities { city-id: city-id }
      (merge city {
        urbanization-score: new-urban-score,
        infrastructure-score: new-infra-score,
        composite-index: composite,
        last-updated: stacks-block-height
      })
    )
    (ok composite)
  )
)

;; Open a synthetic position on a city index
(define-public (open-position (city-id uint) (direction uint) (leverage-bps uint))
  (let (
    (city (unwrap! (map-get? cities { city-id: city-id }) ERR_CITY_NOT_FOUND))
    (pos-id (var-get next-position-id))
    (stake-amount (stx-get-balance tx-sender))
    (user-count (default-to { count: u0 } (map-get? user-position-count { user: tx-sender })))
  )
    (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
    (asserts! (get is-active city) ERR_CITY_INACTIVE)
    (asserts! (or (is-eq direction DIRECTION_LONG) (is-eq direction DIRECTION_SHORT)) ERR_INVALID_DIRECTION)
    (asserts! (<= leverage-bps MAX_LEVERAGE) ERR_INVALID_AMOUNT)
    (asserts! (>= leverage-bps BPS_DENOMINATOR) ERR_INVALID_AMOUNT)
    (asserts! (>= (stx-get-balance tx-sender) MIN_STAKE) ERR_INSUFFICIENT_BALANCE)
    ;; Transfer stake to contract
    (try! (stx-transfer? MIN_STAKE tx-sender (as-contract tx-sender)))
    ;; Record the position
    (map-set positions { position-id: pos-id }
      {
        owner: tx-sender,
        city-id: city-id,
        direction: direction,
        stake-amount: MIN_STAKE,
        leverage-bps: leverage-bps,
        entry-index: (get composite-index city),
        is-settled: false,
        settled-pnl: 0,
        opened-at: stacks-block-height
      }
    )
    ;; Update city total positions
    (map-set cities { city-id: city-id }
      (merge city { total-positions: (+ (get total-positions city) u1) })
    )
    ;; Update user position count
    (map-set user-position-count { user: tx-sender }
      { count: (+ (get count user-count) u1) }
    )
    ;; Increment global position counter
    (var-set next-position-id (+ pos-id u1))
    (ok pos-id)
  )
)

;; Open a position with a custom stake amount
(define-public (open-position-with-stake (city-id uint) (direction uint) (leverage-bps uint) (stake uint))
  (let (
    (city (unwrap! (map-get? cities { city-id: city-id }) ERR_CITY_NOT_FOUND))
    (pos-id (var-get next-position-id))
    (user-count (default-to { count: u0 } (map-get? user-position-count { user: tx-sender })))
  )
    (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
    (asserts! (get is-active city) ERR_CITY_INACTIVE)
    (asserts! (or (is-eq direction DIRECTION_LONG) (is-eq direction DIRECTION_SHORT)) ERR_INVALID_DIRECTION)
    (asserts! (<= leverage-bps MAX_LEVERAGE) ERR_INVALID_AMOUNT)
    (asserts! (>= leverage-bps BPS_DENOMINATOR) ERR_INVALID_AMOUNT)
    (asserts! (>= stake MIN_STAKE) ERR_INVALID_AMOUNT)
    (asserts! (>= (stx-get-balance tx-sender) stake) ERR_INSUFFICIENT_BALANCE)
    ;; Transfer stake to contract
    (try! (stx-transfer? stake tx-sender (as-contract tx-sender)))
    ;; Record the position
    (map-set positions { position-id: pos-id }
      {
        owner: tx-sender,
        city-id: city-id,
        direction: direction,
        stake-amount: stake,
        leverage-bps: leverage-bps,
        entry-index: (get composite-index city),
        is-settled: false,
        settled-pnl: 0,
        opened-at: stacks-block-height
      }
    )
    ;; Update city total positions
    (map-set cities { city-id: city-id }
      (merge city { total-positions: (+ (get total-positions city) u1) })
    )
    ;; Update user position count
    (map-set user-position-count { user: tx-sender }
      { count: (+ (get count user-count) u1) }
    )
    (var-set next-position-id (+ pos-id u1))
    (ok pos-id)
  )
)

;; Settle (close) a position and realize PnL
(define-public (settle-position (position-id uint))
  (let (
    (position (unwrap! (map-get? positions { position-id: position-id }) ERR_POSITION_NOT_FOUND))
    (city (unwrap! (map-get? cities { city-id: (get city-id position) }) ERR_CITY_NOT_FOUND))
    (pnl (calculate-pnl
            (get stake-amount position)
            (get leverage-bps position)
            (get entry-index position)
            (get composite-index city)
            (get direction position)))
    (stake (get stake-amount position))
    (payout (if (> pnl 0)
               (to-uint (+ (to-int stake) pnl))
               (if (> (to-int stake) (* pnl (- 0 1)))
                   (to-uint (+ (to-int stake) pnl))
                   u0)))
  )
    (asserts! (is-eq (get owner position) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (get is-settled position)) ERR_POSITION_ALREADY_SETTLED)
    ;; Update position as settled
    (map-set positions { position-id: position-id }
      (merge position {
        is-settled: true,
        settled-pnl: pnl
      })
    )
    ;; Transfer payout back to user if positive
    (if (> payout u0)
      (begin
        (try! (as-contract (stx-transfer? payout tx-sender (get owner position))))
        (ok pnl)
      )
      (ok pnl)
    )
  )
)

;; Admin: Set oracle address
(define-public (set-oracle (new-oracle principal))
  (begin
    (asserts! (is-admin) ERR_UNAUTHORIZED)
    (var-set oracle-address new-oracle)
    (ok true)
  )
)

;; Admin: Toggle city active status
(define-public (toggle-city-status (city-id uint))
  (let (
    (city (unwrap! (map-get? cities { city-id: city-id }) ERR_CITY_NOT_FOUND))
  )
    (asserts! (is-admin) ERR_UNAUTHORIZED)
    (map-set cities { city-id: city-id }
      (merge city { is-active: (not (get is-active city)) })
    )
    (ok (not (get is-active city)))
  )
)

;; Admin: Update platform fee
(define-public (set-platform-fee (new-fee-bps uint))
  (begin
    (asserts! (is-admin) ERR_UNAUTHORIZED)
    (asserts! (<= new-fee-bps u500) ERR_INVALID_AMOUNT)
    (var-set platform-fee-bps new-fee-bps)
    (ok true)
  )
)

;; Admin: Withdraw accumulated protocol fees
(define-public (withdraw-fees)
  (let (
    (fees (var-get protocol-fees))
  )
    (asserts! (is-admin) ERR_UNAUTHORIZED)
    (asserts! (> fees u0) ERR_INVALID_AMOUNT)
    (var-set protocol-fees u0)
    (try! (as-contract (stx-transfer? fees tx-sender CONTRACT_OWNER)))
    (ok fees)
  )
)

;; Admin: Pause/unpause the contract
(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-admin) ERR_UNAUTHORIZED)
    (var-set is-paused paused)
    (ok true)
  )
)

;; =====================
;; Read-Only Functions
;; =====================

;; Get city data by id
(define-read-only (get-city (city-id uint))
  (map-get? cities { city-id: city-id })
)

;; Get city id by name
(define-read-only (get-city-id-by-name (name (string-ascii 64)))
  (map-get? city-name-to-id { name: name })
)

;; Get position data
(define-read-only (get-position (position-id uint))
  (map-get? positions { position-id: position-id })
)

;; Get total number of cities
(define-read-only (get-total-cities)
  (var-get total-cities)
)

;; Get next position id (total positions opened)
(define-read-only (get-total-positions)
  (- (var-get next-position-id) u1)
)

;; Get user position count
(define-read-only (get-user-position-count (user principal))
  (default-to { count: u0 } (map-get? user-position-count { user: user }))
)

;; Get the current composite index for a city
(define-read-only (get-composite-index (city-id uint))
  (match (map-get? cities { city-id: city-id })
    city (ok (get composite-index city))
    ERR_CITY_NOT_FOUND
  )
)

;; Estimate unrealized PnL for an open position
(define-read-only (estimate-pnl (position-id uint))
  (match (map-get? positions { position-id: position-id })
    position
      (match (map-get? cities { city-id: (get city-id position) })
        city
          (let (
            (entry (get entry-index position))
            (current (get composite-index city))
            (diff (abs-diff current entry))
            (is-gain (if (is-eq (get direction position) DIRECTION_LONG)
                         (> current entry)
                         (< current entry)))
            (raw (/ (* (* (get stake-amount position) (get leverage-bps position)) diff)
                    (* BPS_DENOMINATOR (if (> entry u0) entry u1))))
          )
            (ok (if is-gain (to-int raw) (* (to-int raw) (- 0 1))))
          )
        ERR_CITY_NOT_FOUND
      )
    ERR_POSITION_NOT_FOUND
  )
)

;; Get oracle address
(define-read-only (get-oracle)
  (var-get oracle-address)
)

;; Get platform fee in bps
(define-read-only (get-platform-fee)
  (var-get platform-fee-bps)
)

;; Get accumulated protocol fees
(define-read-only (get-protocol-fees)
  (var-get protocol-fees)
)

;; Check if contract is paused
(define-read-only (get-is-paused)
  (var-get is-paused)
)
