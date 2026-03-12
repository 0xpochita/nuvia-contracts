// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable2Step, Ownable} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title MockUSDC
/// @notice Mock USDC token (6 decimals) with transfer restrictions for testnet
/// @dev Only authorized addresses (nuviaVault, protocol, feeReceiver) can transfer
contract MockUSDC is ERC20, Ownable2Step {
    uint8 private constant DECIMALS = 6;

    address public nuviaVault;
    address public protocol;
    address public feeReceiver;

    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    error TransferNotAuthorized();
    error NotNuviaVault();
    error ZeroAddress();

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    event NuviaVaultUpdated(address indexed newVault);
    event ProtocolUpdated(address indexed newProtocol);
    event FeeReceiverUpdated(address indexed newFeeReceiver);

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor() ERC20("MockUSDC", "USDC") Ownable(msg.sender) {}

    /*//////////////////////////////////////////////////////////////
                            MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier onlyNuviaVault() {
        if (msg.sender != nuviaVault) revert NotNuviaVault();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function decimals() public pure override returns (uint8) {
        return DECIMALS;
    }

    /*//////////////////////////////////////////////////////////////
                            CORE FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function mint(address to, uint256 amount) external onlyNuviaVault {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlyNuviaVault {
        _burn(from, amount);
    }

    function claim(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }

    /*//////////////////////////////////////////////////////////////
                            ADMIN SETTERS
    //////////////////////////////////////////////////////////////*/

    function setNuviaVault(address vault) external onlyOwner {
        if (vault == address(0)) revert ZeroAddress();
        nuviaVault = vault;
        emit NuviaVaultUpdated(vault);
    }

    function setProtocol(address _protocol) external onlyOwner {
        if (_protocol == address(0)) revert ZeroAddress();
        protocol = _protocol;
        emit ProtocolUpdated(_protocol);
    }

    function setFeeReceiver(address _feeReceiver) external onlyOwner {
        if (_feeReceiver == address(0)) revert ZeroAddress();
        feeReceiver = _feeReceiver;
        emit FeeReceiverUpdated(_feeReceiver);
    }

    /*//////////////////////////////////////////////////////////////
                        TRANSFER RESTRICTION
    //////////////////////////////////////////////////////////////*/

    function _update(address from, address to, uint256 amount) internal override {
        // Allow mint (from == address(0)) and burn (to == address(0))
        if (from == address(0) || to == address(0)) {
            super._update(from, to, amount);
            return;
        }

        bool isFromAuthorized = from == protocol || from == nuviaVault || from == feeReceiver;
        bool isToAuthorized   = to == protocol   || to == nuviaVault   || to == feeReceiver;

        if (!isFromAuthorized || !isToAuthorized) revert TransferNotAuthorized();

        super._update(from, to, amount);
    }
}
