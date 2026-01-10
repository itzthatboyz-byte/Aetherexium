// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/*
Aetherexium (AEX) - Payment Token (improved)
- Fixed supply: 100,000,000 AEX
- Burnable (users can destroy their tokens)
- Pausable (owner can pause transfers)
- Transfer fee (basis points) sent to feeRecipient
- Owner can exclude addresses from fees (emits events)
- Reentrancy protection around transfer fee logic (mutex)
- Fee rounding adjusted to avoid precision loss (round up)
*/

import "https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v4.9.3/contracts/token/ERC20/ERC20.sol";
import "https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v4.9.3/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v4.9.3/contracts/security/Pausable.sol";
import "https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v4.9.3/contracts/access/Ownable.sol";
import "https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v4.9.3/contracts/token/ERC20/IERC20.sol";

contract Aetherexium is ERC20, ERC20Burnable, Pausable, Ownable {
    uint8 private constant _DECIMALS = 18;
    uint256 public constant INITIAL_SUPPLY = 100_000_000 * 10 ** _DECIMALS; // 100M AEX

    uint256 public transferFeeBasisPoints;
    address public feeRecipient;

    mapping(address => bool) public isFeeExempt;

    // Simple mutex to prevent reentrancy during transfer fee handling
    bool private _transferLock;

    // Events
    event TransferFeeUpdated(uint256 newFee);
    event FeeRecipientUpdated(address indexed newRecipient);
    event FeeExemptionUpdated(address indexed account, bool isExempt);

    constructor(address _feeRecipient, uint256 _initialFeeBps) ERC20("Aetherexium", "AEX") {
        require(_feeRecipient != address(0), "Invalid fee recipient");
        feeRecipient = _feeRecipient;
        transferFeeBasisPoints = _initialFeeBps;

        _mint(msg.sender, INITIAL_SUPPLY);

        // Exempt deployer and feeRecipient from fees by default
        isFeeExempt[msg.sender] = true;
        isFeeExempt[_feeRecipient] = true;

        emit FeeExemptionUpdated(msg.sender, true);
        emit FeeExemptionUpdated(_feeRecipient, true);
    }

    function decimals() public pure override returns (uint8) {
        return _DECIMALS;
    }

    // Owner can set fee (cap at 1000 bps = 10%)
    function setTransferFee(uint256 _bps) external onlyOwner {
        require(_bps <= 1000, "Fee too high (>10%)");
        transferFeeBasisPoints = _bps;
        emit TransferFeeUpdated(_bps);
    }

    function setFeeRecipient(address _recipient) external onlyOwner {
        require(_recipient != address(0), "Invalid address");
        feeRecipient = _recipient;
        emit FeeRecipientUpdated(_recipient);
    }

    function setFeeExempt(address account, bool exempt) external onlyOwner {
        isFeeExempt[account] = exempt;
        emit FeeExemptionUpdated(account, exempt);
    }

    function pause() external onlyOwner { _pause(); }
    function unpause() external onlyOwner { _unpause(); }

    function _beforeTokenTransfer(address from, address to, uint256 amount) internal override {
        require(!paused(), "Token transfers are paused");
        super._beforeTokenTransfer(from, to, amount);
    }

    function _transfer(address from, address to, uint256 amount) internal override {
        // Fast path: no fee or either party exempt
        if (transferFeeBasisPoints == 0 || isFeeExempt[from] || isFeeExempt[to]) {
            super._transfer(from, to, amount);
            return;
        }

        // Prevent reentrancy during the two-transfer sequence
        require(!_transferLock, "Reentrant transfer");
        _transferLock = true;

        // Calculate fee (round up): fee = ceil(amount * bps / 10000)
        uint256 fee = (amount * transferFeeBasisPoints + 9999) / 10000;
        uint256 amountAfterFee = amount - fee;

        // Transfer the net amount to the recipient first
        super._transfer(from, to, amountAfterFee);

        // Transfer the fee to feeRecipient (if fee > 0)
        if (fee > 0) {
            super._transfer(from, feeRecipient, fee);
        }

        _transferLock = false;
    }

    // Rescue tokens accidentally sent to this contract (not AEX itself)
    function rescueERC20(address tokenAddress, address to, uint256 amount) external onlyOwner {
        require(tokenAddress != address(this), "Cannot rescue AEX using this method");
        IERC20(tokenAddress).transfer(to, amount);
    }
}
