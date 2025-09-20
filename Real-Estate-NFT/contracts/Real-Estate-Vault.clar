;; Mortgage-backed NFT Smart Contract
;; A comprehensive system for tokenizing mortgages as NFTs with payment tracking, 
;; default management, and secondary market functionality

;; =================================
;; CONSTANTS AND ERROR CODES
;; =================================

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-MORTGAGE-TERM u360) ;; 30 years in months
(define-constant MIN-DOWN-PAYMENT-PCT u5) ;; 5% minimum down payment
(define-constant LATE-PAYMENT-GRACE-PERIOD u30) ;; 30 days grace period
(define-constant DEFAULT-THRESHOLD u90) ;; 90 days without payment = default
(define-constant MAX-INTEREST-RATE u2000) ;; Maximum 20% interest rate (2000 basis points)
(define-constant MIN-INTEREST-RATE u50) ;; Minimum 0.5% interest rate (50 basis points)
(define-constant MAX-PROPERTY-VALUE u1000000000) ;; Maximum property value (10M STX)
(define-constant MIN-PROPERTY-VALUE u100000) ;; Minimum property value (1K STX)
(define-constant MAX-LOAN-AMOUNT u800000000) ;; Maximum loan amount (8M STX)
(define-constant MIN-LOAN-AMOUNT u10000) ;; Minimum loan amount (100 STX)
(define-constant MAX-PAYMENT-AMOUNT u10000000) ;; Maximum single payment (100K STX)

;; Error codes
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-AUTHORIZED (err u101))
(define-constant ERR-MORTGAGE-NOT-FOUND (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-INVALID-TERM (err u104))
(define-constant ERR-INSUFFICIENT-DOWN-PAYMENT (err u105))
(define-constant ERR-MORTGAGE-ALREADY-PAID (err u106))
(define-constant ERR-PAYMENT-OVERDUE (err u107))
(define-constant ERR-MORTGAGE-IN-DEFAULT (err u108))
(define-constant ERR-INSUFFICIENT-BALANCE (err u109))
(define-constant ERR-TRANSFER-FAILED (err u110))
(define-constant ERR-INVALID-RECIPIENT (err u111))
(define-constant ERR-MORTGAGE-NOT-APPROVED (err u112))
(define-constant ERR-ALREADY-APPROVED (err u113))
(define-constant ERR-INVALID-BLOCK-HEIGHT (err u114))
(define-constant ERR-INVALID-INTEREST-RATE (err u115))
(define-constant ERR-INVALID-PROPERTY-VALUE (err u116))
(define-constant ERR-INVALID-BORROWER (err u117))
(define-constant ERR-INVALID-ADDRESS (err u118))

;; =================================
;; DATA VARIABLES
;; =================================

;; Global state variables
(define-data-var next-mortgage-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var total-mortgages-created uint u0)
(define-data-var total-active-mortgages uint u0)
(define-data-var total-volume uint u0)

;; =================================
;; DATA MAPS
;; =================================

;; Core mortgage data structure
(define-map mortgages
    { mortgage-id: uint }
    {
        borrower: principal,
        lender: principal,
        property-address: (string-ascii 256),
        property-value: uint,
        loan-amount: uint,
        interest-rate: uint, ;; basis points (e.g., 500 = 5.00%)
        term-months: uint,
        monthly-payment: uint,
        down-payment: uint,
        origination-date: uint,
        maturity-date: uint,
        status: (string-ascii 20), ;; "active", "paid-off", "defaulted", "foreclosed"
        payments-made: uint,
        total-payments: uint,
        remaining-balance: uint,
        last-payment-date: uint,
        next-payment-due: uint,
        late-fees: uint,
        is-securitized: bool
    }
)

;; NFT ownership and metadata
(define-map mortgage-nft-owners
    { mortgage-id: uint }
    { owner: principal }
)

;; Payment history tracking
(define-map payment-history
    { mortgage-id: uint, payment-number: uint }
    {
        amount: uint,
        payment-date: uint,
        principal-paid: uint,
        interest-paid: uint,
        late-fee: uint,
        remaining-balance: uint
    }
)

;; Market operations
(define-map market-listings
    { mortgage-id: uint }
    {
        seller: principal,
        asking-price: uint,
        listed-at: uint,
        is-active: bool
    }
)

;; Approval system for transfers
(define-map mortgage-approvals
    { owner: principal, spender: principal, mortgage-id: uint }
    { approved: bool }
)

;; Operator approvals (approve all)
(define-map operator-approvals
    { owner: principal, operator: principal }
    { approved: bool }
)

;; Default management
(define-map default-records
    { mortgage-id: uint }
    {
        default-date: uint,
        days-overdue: uint,
        total-amount-due: uint,
        foreclosure-initiated: bool,
        foreclosure-date: (optional uint)
    }
)

;; =================================
;; VALIDATION FUNCTIONS
;; =================================

;; Validate borrower address
(define-private (is-valid-borrower (borrower principal))
    (and 
        (not (is-eq borrower tx-sender)) ;; Borrower cannot be the lender
        (not (is-eq borrower CONTRACT-OWNER)) ;; Borrower cannot be contract owner
    )
)

;; Validate property address
(define-private (is-valid-property-address (address (string-ascii 256)))
    (and
        (> (len address) u0) ;; Must not be empty
        (< (len address) u257) ;; Must fit in the defined size
    )
)

;; Validate interest rate
(define-private (is-valid-interest-rate (rate uint))
    (and 
        (>= rate MIN-INTEREST-RATE)
        (<= rate MAX-INTEREST-RATE)
    )
)

;; Validate property value
(define-private (is-valid-property-value (value uint))
    (and
        (>= value MIN-PROPERTY-VALUE)
        (<= value MAX-PROPERTY-VALUE)
    )
)

;; Validate loan amount
(define-private (is-valid-loan-amount (amount uint))
    (and
        (>= amount MIN-LOAN-AMOUNT)
        (<= amount MAX-LOAN-AMOUNT)
    )
)

;; Validate term months
(define-private (is-valid-term (term uint))
    (and
        (> term u0)
        (<= term MAX-MORTGAGE-TERM)
    )
)

;; Validate payment amount
(define-private (is-valid-payment-amount (amount uint))
    (and
        (> amount u0)
        (<= amount MAX-PAYMENT-AMOUNT)
    )
)

;; Validate mortgage ID exists
(define-private (is-valid-mortgage-id (mortgage-id uint))
    (and
        (> mortgage-id u0)
        (< mortgage-id (var-get next-mortgage-id))
    )
)

;; =================================
;; PRIVATE FUNCTIONS
;; =================================

;; Calculate monthly payment using amortization formula
(define-private (calculate-monthly-payment (principal uint) (annual-rate uint) (term-months uint))
    (let
        (
            (monthly-rate (/ annual-rate u1200)) ;; Convert annual basis points to monthly decimal
            (payment-factor (/ (* monthly-rate (pow (+ u10000 monthly-rate) term-months))
                              (- (pow (+ u10000 monthly-rate) term-months) u10000)))
        )
        (/ (* principal payment-factor) u10000)
    )
)

;; Check if mortgage exists
(define-private (mortgage-exists (mortgage-id uint))
    (is-some (map-get? mortgages { mortgage-id: mortgage-id }))
)

;; Get mortgage owner
(define-private (get-mortgage-owner (mortgage-id uint))
    (match (map-get? mortgage-nft-owners { mortgage-id: mortgage-id })
        owner-data (get owner owner-data)
        CONTRACT-OWNER
    )
)

;; Calculate interest and principal breakdown
(define-private (calculate-payment-breakdown (remaining-balance uint) (monthly-payment uint) (monthly-rate uint))
    (let
        (
            (interest-payment (/ (* remaining-balance monthly-rate) u10000))
            (principal-payment (- monthly-payment interest-payment))
        )
        {
            interest: interest-payment,
            principal: (if (> principal-payment remaining-balance) remaining-balance principal-payment)
        }
    )
)

;; Check if payment is overdue
(define-private (is-payment-overdue (next-due uint))
    (> stacks-block-height (+ next-due LATE-PAYMENT-GRACE-PERIOD))
)

;; Calculate late fees
(define-private (calculate-late-fee (monthly-payment uint) (days-late uint))
    (if (> days-late LATE-PAYMENT-GRACE-PERIOD)
        (/ (* monthly-payment u5) u100) ;; 5% of monthly payment
        u0
    )
)

;; Update mortgage status based on payment history
(define-private (update-mortgage-status (mortgage-id uint))
    (match (map-get? mortgages { mortgage-id: mortgage-id })
        mortgage-data
        (let
            (
                (days-since-last-payment (- stacks-block-height (get last-payment-date mortgage-data)))
                (current-status (get status mortgage-data))
            )
            (begin
                (if (and (is-eq current-status "active")
                        (>= days-since-last-payment DEFAULT-THRESHOLD))
                    (begin
                        (map-set mortgages
                            { mortgage-id: mortgage-id }
                            (merge mortgage-data { status: "defaulted" })
                        )
                        (map-set default-records
                            { mortgage-id: mortgage-id }
                            {
                                default-date: stacks-block-height,
                                days-overdue: days-since-last-payment,
                                total-amount-due: (+ (get remaining-balance mortgage-data) (get late-fees mortgage-data)),
                                foreclosure-initiated: false,
                                foreclosure-date: none
                            }
                        )
                    )
                    true
                )
                (ok true)
            )
        )
        (err ERR-MORTGAGE-NOT-FOUND)
    )
)

;; =================================
;; PUBLIC FUNCTIONS - MORTGAGE CREATION
;; =================================

;; Create a new mortgage-backed NFT
(define-public (create-mortgage
    (borrower principal)
    (property-address (string-ascii 256))
    (property-value uint)
    (loan-amount uint)
    (interest-rate uint)
    (term-months uint)
    (down-payment uint))
    (let
        (
            (mortgage-id (var-get next-mortgage-id))
            (min-down-payment (/ (* property-value MIN-DOWN-PAYMENT-PCT) u100))
        )
        ;; Input validation - Check all inputs before using them
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (is-valid-borrower borrower) ERR-INVALID-BORROWER)
        (asserts! (is-valid-property-address property-address) ERR-INVALID-ADDRESS)
        (asserts! (is-valid-property-value property-value) ERR-INVALID-PROPERTY-VALUE)
        (asserts! (is-valid-loan-amount loan-amount) ERR-INVALID-AMOUNT)
        (asserts! (is-valid-interest-rate interest-rate) ERR-INVALID-INTEREST-RATE)
        (asserts! (is-valid-term term-months) ERR-INVALID-TERM)
        (asserts! (> property-value loan-amount) ERR-INVALID-AMOUNT)
        (asserts! (>= down-payment min-down-payment) ERR-INSUFFICIENT-DOWN-PAYMENT)
        
        ;; Now safe to use validated inputs
        (let
            (
                (monthly-payment (calculate-monthly-payment loan-amount interest-rate term-months))
                (maturity-date (+ stacks-block-height (* term-months u144))) ;; Assuming ~144 blocks per day
            )
            
            ;; Create mortgage record with validated inputs
            (map-set mortgages
                { mortgage-id: mortgage-id }
                {
                    borrower: borrower,
                    lender: tx-sender,
                    property-address: property-address,
                    property-value: property-value,
                    loan-amount: loan-amount,
                    interest-rate: interest-rate,
                    term-months: term-months,
                    monthly-payment: monthly-payment,
                    down-payment: down-payment,
                    origination-date: stacks-block-height,
                    maturity-date: maturity-date,
                    status: "active",
                    payments-made: u0,
                    total-payments: term-months,
                    remaining-balance: loan-amount,
                    last-payment-date: stacks-block-height,
                    next-payment-due: (+ stacks-block-height u144), ;; Next month
                    late-fees: u0,
                    is-securitized: false
                }
            )
            
            ;; Set NFT owner
            (map-set mortgage-nft-owners
                { mortgage-id: mortgage-id }
                { owner: tx-sender }
            )
            
            ;; Update global state
            (var-set next-mortgage-id (+ mortgage-id u1))
            (var-set total-mortgages-created (+ (var-get total-mortgages-created) u1))
            (var-set total-active-mortgages (+ (var-get total-active-mortgages) u1))
            (var-set total-volume (+ (var-get total-volume) loan-amount))
            
            ;; Emit creation event
            (print {
                event: "mortgage-created",
                mortgage-id: mortgage-id,
                borrower: borrower,
                loan-amount: loan-amount,
                monthly-payment: monthly-payment
            })
            
            (ok mortgage-id)
        )
    )
)

;; =================================
;; PUBLIC FUNCTIONS - PAYMENTS
;; =================================

;; Make a mortgage payment
(define-public (make-payment (mortgage-id uint) (payment-amount uint))
    (begin
        ;; Validate inputs first
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (is-valid-mortgage-id mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        (asserts! (is-valid-payment-amount payment-amount) ERR-INVALID-AMOUNT)
        
        ;; Now safe to use validated mortgage-id
        (match (map-get? mortgages { mortgage-id: mortgage-id })
            mortgage-data
            (let
                (
                    (borrower (get borrower mortgage-data))
                    (current-balance (get remaining-balance mortgage-data))
                    (monthly-payment (get monthly-payment mortgage-data))
                    (monthly-rate (/ (get interest-rate mortgage-data) u1200))
                    (payment-breakdown (calculate-payment-breakdown current-balance monthly-payment monthly-rate))
                    (interest-portion (get interest payment-breakdown))
                    (principal-portion (get principal payment-breakdown))
                    (new-balance (- current-balance principal-portion))
                    (payment-number (+ (get payments-made mortgage-data) u1))
                    (days-late (if (> stacks-block-height (get next-payment-due mortgage-data))
                                  (- stacks-block-height (get next-payment-due mortgage-data))
                                  u0))
                    (late-fee (calculate-late-fee monthly-payment days-late))
                    (total-payment-due (+ monthly-payment late-fee))
                )
                ;; Additional validations
                (asserts! (is-eq tx-sender borrower) ERR-NOT-AUTHORIZED)
                (asserts! (is-eq (get status mortgage-data) "active") ERR-MORTGAGE-IN-DEFAULT)
                (asserts! (>= payment-amount total-payment-due) ERR-INSUFFICIENT-BALANCE)
                (asserts! (> current-balance u0) ERR-MORTGAGE-ALREADY-PAID)
                
                ;; Record payment history with validated data
                (map-set payment-history
                    { mortgage-id: mortgage-id, payment-number: payment-number }
                    {
                        amount: payment-amount,
                        payment-date: stacks-block-height,
                        principal-paid: principal-portion,
                        interest-paid: interest-portion,
                        late-fee: late-fee,
                        remaining-balance: new-balance
                    }
                )
                
                ;; Update mortgage record with validated data
                (map-set mortgages
                    { mortgage-id: mortgage-id }
                    (merge mortgage-data {
                        payments-made: payment-number,
                        remaining-balance: new-balance,
                        last-payment-date: stacks-block-height,
                        next-payment-due: (+ stacks-block-height u144), ;; Next month
                        late-fees: (+ (get late-fees mortgage-data) late-fee),
                        status: (if (is-eq new-balance u0) "paid-off" "active")
                    })
                )
                
                ;; Update global counters if paid off
                (if (is-eq new-balance u0)
                    (var-set total-active-mortgages (- (var-get total-active-mortgages) u1))
                    true
                )
                
                ;; Emit payment event
                (print {
                    event: "payment-made",
                    mortgage-id: mortgage-id,
                    payment-number: payment-number,
                    amount: payment-amount,
                    principal: principal-portion,
                    interest: interest-portion,
                    late-fee: late-fee,
                    remaining-balance: new-balance
                })
                
                (ok true)
            )
            ERR-MORTGAGE-NOT-FOUND
        )
    )
)

;; =================================
;; PUBLIC FUNCTIONS - NFT OPERATIONS
;; =================================

;; Transfer mortgage NFT
(define-public (transfer (mortgage-id uint) (sender principal) (recipient principal))
    (begin
        ;; Validate inputs first
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (is-valid-mortgage-id mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        (asserts! (mortgage-exists mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        (asserts! (not (is-eq sender recipient)) ERR-INVALID-RECIPIENT)
        
        ;; Now safe to use validated mortgage-id
        (let
            (
                (current-owner (get-mortgage-owner mortgage-id))
            )
            ;; Additional validations
            (asserts! (is-eq current-owner sender) ERR-NOT-AUTHORIZED)
            (asserts! (or (is-eq tx-sender sender)
                         (is-eq tx-sender recipient)
                         (default-to false (get approved (map-get? mortgage-approvals 
                            { owner: sender, spender: tx-sender, mortgage-id: mortgage-id })))
                         (default-to false (get approved (map-get? operator-approvals
                            { owner: sender, operator: tx-sender })))) ERR-NOT-AUTHORIZED)
            
            ;; Clear any existing approval
            (map-delete mortgage-approvals { owner: sender, spender: tx-sender, mortgage-id: mortgage-id })
            
            ;; Transfer ownership
            (map-set mortgage-nft-owners
                { mortgage-id: mortgage-id }
                { owner: recipient }
            )
            
            ;; Update lender in mortgage data
            (match (map-get? mortgages { mortgage-id: mortgage-id })
                mortgage-data
                (map-set mortgages
                    { mortgage-id: mortgage-id }
                    (merge mortgage-data { lender: recipient })
                )
                false
            )
            
            ;; Emit transfer event
            (print {
                event: "transfer",
                mortgage-id: mortgage-id,
                from: sender,
                to: recipient
            })
            
            (ok true)
        )
    )
)

;; Approve spender for specific mortgage NFT
(define-public (approve (spender principal) (mortgage-id uint))
    (begin
        ;; Validate inputs first
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (is-valid-mortgage-id mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        (asserts! (mortgage-exists mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        (asserts! (not (is-eq tx-sender spender)) ERR-INVALID-RECIPIENT)
        
        ;; Now safe to use validated mortgage-id
        (let
            (
                (current-owner (get-mortgage-owner mortgage-id))
            )
            (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
            
            (map-set mortgage-approvals
                { owner: tx-sender, spender: spender, mortgage-id: mortgage-id }
                { approved: true }
            )
            
            (print {
                event: "approval",
                owner: tx-sender,
                spender: spender,
                mortgage-id: mortgage-id
            })
            
            (ok true)
        )
    )
)

;; Set approval for all mortgages
(define-public (set-approval-for-all (operator principal) (approved bool))
    (begin
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (not (is-eq tx-sender operator)) ERR-INVALID-RECIPIENT)
        
        (map-set operator-approvals
            { owner: tx-sender, operator: operator }
            { approved: approved }
        )
        
        (print {
            event: "approval-for-all",
            owner: tx-sender,
            operator: operator,
            approved: approved
        })
        
        (ok approved)
    )
)

;; =================================
;; PUBLIC FUNCTIONS - MARKETPLACE
;; =================================

;; List mortgage for sale
(define-public (list-for-sale (mortgage-id uint) (asking-price uint))
    (begin
        ;; Validate inputs first
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (is-valid-mortgage-id mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        (asserts! (mortgage-exists mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        (asserts! (> asking-price u0) ERR-INVALID-AMOUNT)
        
        ;; Now safe to use validated mortgage-id
        (let
            (
                (current-owner (get-mortgage-owner mortgage-id))
            )
            (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
            
            (map-set market-listings
                { mortgage-id: mortgage-id }
                {
                    seller: tx-sender,
                    asking-price: asking-price,
                    listed-at: stacks-block-height,
                    is-active: true
                }
            )
            
            (print {
                event: "listed-for-sale",
                mortgage-id: mortgage-id,
                seller: tx-sender,
                asking-price: asking-price
            })
            
            (ok true)
        )
    )
)

;; Purchase mortgage from marketplace
(define-public (purchase-mortgage (mortgage-id uint))
    (begin
        ;; Validate inputs first
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (is-valid-mortgage-id mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        
        ;; Now safe to use validated mortgage-id
        (match (map-get? market-listings { mortgage-id: mortgage-id })
            listing-data
            (let
                (
                    (seller (get seller listing-data))
                    (asking-price (get asking-price listing-data))
                    (is-active (get is-active listing-data))
                )
                (asserts! is-active ERR-MORTGAGE-NOT-FOUND)
                (asserts! (not (is-eq tx-sender seller)) ERR-NOT-AUTHORIZED)
                
                ;; Transfer payment (simplified - in real implementation would use STX transfer)
                ;; (try! (stx-transfer? asking-price tx-sender seller))
                
                ;; Transfer NFT ownership
                (try! (transfer mortgage-id seller tx-sender))
                
                ;; Remove listing
                (map-set market-listings
                    { mortgage-id: mortgage-id }
                    (merge listing-data { is-active: false })
                )
                
                (print {
                    event: "mortgage-purchased",
                    mortgage-id: mortgage-id,
                    buyer: tx-sender,
                    seller: seller,
                    price: asking-price
                })
                
                (ok true)
            )
            ERR-MORTGAGE-NOT-FOUND
        )
    )
)

;; =================================
;; PUBLIC FUNCTIONS - DEFAULT MANAGEMENT
;; =================================

;; Initiate foreclosure process
(define-public (initiate-foreclosure (mortgage-id uint))
    (begin
        ;; Validate inputs first
        (asserts! (not (var-get contract-paused)) (err u999))
        (asserts! (is-valid-mortgage-id mortgage-id) ERR-MORTGAGE-NOT-FOUND)
        
        ;; Now safe to use validated mortgage-id
        (let
            (
                (current-owner (get-mortgage-owner mortgage-id))
            )
            (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
            
            ;; Update mortgage status and handle the result
            (match (update-mortgage-status mortgage-id)
                success-result
                (match (map-get? mortgages { mortgage-id: mortgage-id })
                    mortgage-data
                    (begin
                        (asserts! (is-eq (get status mortgage-data) "defaulted") ERR-MORTGAGE-NOT-APPROVED)
                        
                        ;; Update default record
                        (map-set default-records
                            { mortgage-id: mortgage-id }
                            {
                                default-date: (get last-payment-date mortgage-data),
                                days-overdue: (- stacks-block-height (get next-payment-due mortgage-data)),
                                total-amount-due: (+ (get remaining-balance mortgage-data) (get late-fees mortgage-data)),
                                foreclosure-initiated: true,
                                foreclosure-date: (some stacks-block-height)
                            }
                        )
                        
                        ;; Update mortgage status
                        (map-set mortgages
                            { mortgage-id: mortgage-id }
                            (merge mortgage-data { status: "foreclosed" })
                        )
                        
                        (print {
                            event: "foreclosure-initiated",
                            mortgage-id: mortgage-id,
                            lender: tx-sender
                        })
                        
                        (ok true)
                    )
                    ERR-MORTGAGE-NOT-FOUND
                )
                error-result error-result
            )
        )
    )
)

;; =================================
;; READ-ONLY FUNCTIONS
;; =================================

;; Get mortgage details
(define-read-only (get-mortgage (mortgage-id uint))
    (map-get? mortgages { mortgage-id: mortgage-id })
)

;; Get NFT owner
(define-read-only (get-owner (mortgage-id uint))
    (ok (get-mortgage-owner mortgage-id))
)

;; Get payment history
(define-read-only (get-payment-history (mortgage-id uint) (payment-number uint))
    (map-get? payment-history { mortgage-id: mortgage-id, payment-number: payment-number })
)

;; Get market listing
(define-read-only (get-market-listing (mortgage-id uint))
    (map-get? market-listings { mortgage-id: mortgage-id })
)

;; Check if address is approved
(define-read-only (is-approved-for (owner principal) (spender principal) (mortgage-id uint))
    (default-to false (get approved (map-get? mortgage-approvals 
        { owner: owner, spender: spender, mortgage-id: mortgage-id })))
)

;; Check if operator is approved for all
(define-read-only (is-approved-for-all (owner principal) (operator principal))
    (default-to false (get approved (map-get? operator-approvals
        { owner: owner, operator: operator })))
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-mortgages: (var-get total-mortgages-created),
        active-mortgages: (var-get total-active-mortgages),
        total-volume: (var-get total-volume),
        next-mortgage-id: (var-get next-mortgage-id),
        contract-paused: (var-get contract-paused)
    }
)

;; Get default information
(define-read-only (get-default-info (mortgage-id uint))
    (map-get? default-records { mortgage-id: mortgage-id })
)

;; Calculate current payment due
(define-read-only (get-payment-due (mortgage-id uint))
    (match (map-get? mortgages { mortgage-id: mortgage-id })
        mortgage-data
        (let
            (
                (monthly-payment (get monthly-payment mortgage-data))
                (next-due (get next-payment-due mortgage-data))
                (days-late (if (> stacks-block-height next-due) (- stacks-block-height next-due) u0))
                (late-fee (calculate-late-fee monthly-payment days-late))
            )
            (ok {
                monthly-payment: monthly-payment,
                late-fee: late-fee,
                total-due: (+ monthly-payment late-fee),
                days-late: days-late,
                next-due-date: next-due
            })
        )
        ERR-MORTGAGE-NOT-FOUND
    )
)

;; =================================
;; ADMIN FUNCTIONS
;; =================================

;; Pause