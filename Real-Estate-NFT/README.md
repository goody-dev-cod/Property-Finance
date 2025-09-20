# Mortgage-backed NFT Smart Contract

A comprehensive Clarity smart contract system for tokenizing mortgages as NFTs with payment tracking, default management, and secondary market functionality on the Stacks blockchain.

## Overview

This smart contract enables the creation of mortgage-backed securities as non-fungible tokens (NFTs), allowing lenders to tokenize mortgages and trade them on a secondary market. The system includes comprehensive payment tracking, default management, and foreclosure processes.

## Features

### Core Functionality
- **Mortgage Tokenization**: Convert real estate mortgages into tradeable NFTs
- **Payment Processing**: Track monthly payments with automatic interest/principal calculation
- **Secondary Market**: Built-in marketplace for trading mortgage NFTs
- **Default Management**: Automated tracking of overdue payments and foreclosure processes
- **Payment History**: Complete audit trail of all mortgage payments

### Key Capabilities
- Automated monthly payment calculations using amortization formulas
- Late fee calculation with configurable grace periods
- Default detection and foreclosure initiation
- NFT transfer and approval mechanisms
- Market listing and purchase functionality
- Comprehensive validation and error handling

## Technical Specifications

### Constants and Limits
- **Maximum Mortgage Term**: 360 months (30 years)
- **Minimum Down Payment**: 5% of property value
- **Grace Period**: 30 days for late payments
- **Default Threshold**: 90 days without payment
- **Interest Rate Range**: 0.5% - 20% annually
- **Property Value Range**: 1,000 - 10,000,000 STX
- **Loan Amount Range**: 100 - 8,000,000 STX

### Data Structures

#### Mortgage Record
```clarity
{
  borrower: principal,
  lender: principal,
  property-address: string,
  property-value: uint,
  loan-amount: uint,
  interest-rate: uint, // basis points
  term-months: uint,
  monthly-payment: uint,
  down-payment: uint,
  origination-date: uint,
  maturity-date: uint,
  status: string, // "active", "paid-off", "defaulted", "foreclosed"
  payments-made: uint,
  total-payments: uint,
  remaining-balance: uint,
  last-payment-date: uint,
  next-payment-due: uint,
  late-fees: uint,
  is-securitized: bool
}
```

#### Payment History
```clarity
{
  amount: uint,
  payment-date: uint,
  principal-paid: uint,
  interest-paid: uint,
  late-fee: uint,
  remaining-balance: uint
}
```

## Functions

### Mortgage Creation

#### `create-mortgage`
Creates a new mortgage-backed NFT.

**Parameters:**
- `borrower`: Principal address of the borrower
- `property-address`: Property address string (max 256 characters)
- `property-value`: Total property value in STX
- `loan-amount`: Loan amount in STX
- `interest-rate`: Annual interest rate in basis points (e.g., 500 = 5%)
- `term-months`: Loan term in months
- `down-payment`: Down payment amount in STX

**Returns:** Mortgage ID (uint)

**Validations:**
- Borrower cannot be lender or contract owner
- Property address must be valid and non-empty
- Property value must be within allowed range
- Loan amount must be less than property value
- Interest rate must be within allowed range
- Down payment must meet minimum requirement (5%)

### Payment Management

#### `make-payment`
Process a mortgage payment from the borrower.

**Parameters:**
- `mortgage-id`: ID of the mortgage
- `payment-amount`: Payment amount in STX

**Features:**
- Automatic interest/principal calculation
- Late fee assessment for overdue payments
- Payment history recording
- Balance updates
- Status changes (active to paid-off)

### NFT Operations

#### `transfer`
Transfer mortgage NFT ownership.

**Parameters:**
- `mortgage-id`: ID of the mortgage NFT
- `sender`: Current owner address
- `recipient`: New owner address

#### `approve`
Approve another address to transfer a specific mortgage NFT.

**Parameters:**
- `spender`: Address to approve
- `mortgage-id`: ID of the mortgage NFT

#### `set-approval-for-all`
Set approval for all mortgages owned by the caller.

**Parameters:**
- `operator`: Address to approve/revoke
- `approved`: Boolean approval status

### Marketplace Functions

#### `list-for-sale`
List a mortgage NFT for sale in the marketplace.

**Parameters:**
- `mortgage-id`: ID of the mortgage NFT
- `asking-price`: Asking price in STX

#### `purchase-mortgage`
Purchase a listed mortgage NFT from the marketplace.

**Parameters:**
- `mortgage-id`: ID of the mortgage NFT to purchase

### Default Management

#### `initiate-foreclosure`
Begin foreclosure process for a defaulted mortgage.

**Parameters:**
- `mortgage-id`: ID of the defaulted mortgage

**Requirements:**
- Mortgage must be in default status (90+ days overdue)
- Only NFT owner can initiate foreclosure

## Read-Only Functions

### Information Retrieval

#### `get-mortgage`
Retrieve complete mortgage information.

#### `get-owner`
Get the current NFT owner of a mortgage.

#### `get-payment-history`
Get payment details for a specific payment number.

#### `get-market-listing`
Get marketplace listing information.

#### `get-contract-stats`
Get contract-wide statistics including total mortgages, active mortgages, and total volume.

#### `get-payment-due`
Calculate current payment due including late fees.

### Approval Checks

#### `is-approved-for`
Check if an address is approved for a specific mortgage.

#### `is-approved-for-all`
Check if an operator is approved for all mortgages of an owner.

## Error Codes

| Code | Description |
|------|-------------|
| 100 | Owner only operation |
| 101 | Not authorized |
| 102 | Mortgage not found |
| 103 | Invalid amount |
| 104 | Invalid term |
| 105 | Insufficient down payment |
| 106 | Mortgage already paid |
| 107 | Payment overdue |
| 108 | Mortgage in default |
| 109 | Insufficient balance |
| 110 | Transfer failed |
| 111 | Invalid recipient |
| 112 | Mortgage not approved |
| 113 | Already approved |
| 114 | Invalid block height |
| 115 | Invalid interest rate |
| 116 | Invalid property value |
| 117 | Invalid borrower |
| 118 | Invalid address |

## Security Considerations

### Access Control
- Borrowers can only make payments on their own mortgages
- NFT owners control transfer and marketplace operations
- Contract owner has administrative privileges
- Comprehensive authorization checks on all operations

### Validation
- All inputs validated before processing
- Range checks on financial amounts
- Status verification before state changes
- Existence checks for mortgage IDs

### State Management
- Atomic updates to prevent inconsistent states
- Proper error handling and rollbacks
- Event logging for all significant operations
- Global statistics tracking

## Integration Notes

### Stacks Blockchain
- Uses Clarity smart contract language
- Integrates with Stacks block height for timing
- Compatible with STX token transfers
- Follows Stacks NFT standards

### Frontend Integration
- All functions return structured responses
- Comprehensive error codes for user feedback
- Event emissions for real-time updates
- Read-only functions for data display