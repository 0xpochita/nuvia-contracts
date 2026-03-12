// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

/// @title IStrategy Interface
/// @notice Interface for all strategy contracts
/// @dev All strategies must implement this interface to be compatible with NuviaVault
interface IStrategy {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    event Deposited(uint256 amount);
    event Withdrawn(uint256 amount);
    event Harvested(uint256 profit);
    event EmergencyWithdraw(uint256 amount);

    /*//////////////////////////////////////////////////////////////
                            STRATEGY INFO
    //////////////////////////////////////////////////////////////*/

    /// @notice Returns the address of the underlying asset
    function asset() external view returns (address);

    /// @notice Returns the address of the vault
    function vault() external view returns (address);

    /// @notice Returns the name of the strategy
    function name() external view returns (string memory);

    /// @notice Returns the estimated APY in basis points (1% = 100)
    function estimatedApy() external view returns (uint256);

    /// @notice Returns the risk level (0=Low, 1=Medium, 2=High)
    function riskLevel() external view returns (uint8);

    /*//////////////////////////////////////////////////////////////
                        BALANCE & ACCOUNTING
    //////////////////////////////////////////////////////////////*/

    /// @notice Returns the total balance of assets in the strategy
    function balanceOf() external view returns (uint256);

    /// @notice Returns the total balance of deployed assets (actively earning)
    function balanceOfPool() external view returns (uint256);

    /// @notice Returns idle balance in the strategy (not deployed)
    function balanceOfWant() external view returns (uint256);

    /*//////////////////////////////////////////////////////////////
                        CORE STRATEGY FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Deposits assets into the strategy
    /// @param amount Amount of assets to deposit
    function deposit(uint256 amount) external;

    /// @notice Withdraws assets from the strategy
    /// @param amount Amount of assets to withdraw
    /// @return withdrawn Actual amount withdrawn
    function withdraw(uint256 amount) external returns (uint256 withdrawn);

    /// @notice Harvests profits and compounds rewards
    /// @return profit Amount of profit harvested
    function harvest() external returns (uint256 profit);

    /// @notice Emergency withdraw all funds (may incur losses)
    function emergencyWithdraw() external;

    /*//////////////////////////////////////////////////////////////
                            ADMIN FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Retires the strategy and returns all funds to vault
    function retireStrategy() external;

    /// @notice Pauses the strategy
    function pause() external;

    /// @notice Unpauses the strategy
    function unpause() external;

    /// @notice Returns whether the strategy is paused
    /// @dev Use isPaused() instead of paused() to avoid conflict with Pausable
    function isPaused() external view returns (bool);
}
