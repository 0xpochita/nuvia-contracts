// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {ERC4626} from "@openzeppelin-contracts/contracts/token/ERC20/extensions/ERC4626.sol";
import {ERC20} from "@openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable2Step, Ownable} from "@openzeppelin-contracts/contracts/access/Ownable2Step.sol";
import {Pausable} from "@openzeppelin-contracts/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {Math} from "@openzeppelin-contracts/contracts/utils/math/Math.sol";
import {IStrategy} from "./interfaces/IStrategy.sol";

/// @title NuviaVault
/// @notice ERC4626-compliant vault for DeFi strategies
/// @dev Allocates assets across multiple strategies to maximize yield.
///      Performance fees are minted as shares to avoid draining idle reserves.
contract NuviaVault is ERC4626, Ownable2Step, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using Math for uint256;

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    /// @notice Array of active strategies
    IStrategy[] public strategies;

    /// @notice Mapping to check if a strategy is active
    mapping(address => bool) public isActiveStrategy;

    /// @notice Maximum number of strategies allowed
    uint256 public constant MAX_STRATEGIES = 20;

    /// @notice Withdrawal queue for strategies (ordered by withdrawal priority)
    IStrategy[] public withdrawalQueue;

    /// @notice Fee collector address
    address public feeCollector;

    /// @notice Keeper address — allowed to call harvest
    address public keeper;

    /// @notice Performance fee in basis points (1% = 100, max 20%)
    uint256 public performanceFee = 1000; // 10%

    /// @notice Management fee in basis points (1% = 100, max 2%)
    uint256 public managementFee = 200; // 2% per year

    /// @notice Last time management fee was collected
    uint256 public lastFeeCollection;

    /// @notice Basis points divisor
    uint256 public constant BPS_DIVISOR = 10000;

    /// @notice Maximum performance fee (20%)
    uint256 public constant MAX_PERFORMANCE_FEE = 2000;

    /// @notice Maximum management fee (2%)
    uint256 public constant MAX_MANAGEMENT_FEE = 200;

    /// @notice Idle buffer: 5% of totalAssets kept in vault for withdrawals
    uint256 public constant IDLE_BUFFER_BPS = 500;

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    event StrategyAdded(address indexed strategy);
    event StrategyRemoved(address indexed strategy);
    event StrategyHarvested(address indexed strategy, uint256 profit);
    event PerformanceFeeCollected(uint256 feeShares, uint256 feeAssets);
    event ManagementFeeCollected(uint256 shares);
    event FeeCollectorUpdated(address indexed newFeeCollector);
    event KeeperUpdated(address indexed newKeeper);
    event PerformanceFeeUpdated(uint256 newFee);
    event ManagementFeeUpdated(uint256 newFee);
    event WithdrawalQueueUpdated(address[] newQueue);
    event EmergencyShutdown();

    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    error ZeroAddress();
    error ZeroAmount();
    error StrategyAlreadyActive();
    error StrategyNotActive();
    error MaxStrategiesReached();
    error InvalidFee();
    error InvalidAsset();
    error InvalidQueueLength();
    error WithdrawalFailed();
    error DepositExceedsMax();
    error Unauthorized();

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @notice Initializes the vault
    /// @param _asset Underlying asset token
    /// @param _name Vault token name
    /// @param _symbol Vault token symbol
    /// @param _feeCollector Fee collector address
    constructor(
        IERC20 _asset,
        string memory _name,
        string memory _symbol,
        address _feeCollector
    ) ERC4626(_asset) ERC20(_name, _symbol) Ownable(msg.sender) {
        if (_feeCollector == address(0)) revert ZeroAddress();

        feeCollector = _feeCollector;
        keeper = msg.sender; // default keeper is deployer
        lastFeeCollection = block.timestamp;
    }

    /*//////////////////////////////////////////////////////////////
                            MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /// @notice Restricts to owner or keeper
    modifier onlyKeeperOrOwner() {
        if (msg.sender != owner() && msg.sender != keeper) revert Unauthorized();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                        STRATEGY MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /// @notice Adds a new strategy
    /// @param strategy Address of the strategy to add
    function addStrategy(address strategy) external onlyOwner {
        if (strategy == address(0)) revert ZeroAddress();
        if (isActiveStrategy[strategy]) revert StrategyAlreadyActive();
        if (strategies.length >= MAX_STRATEGIES) revert MaxStrategiesReached();
        // Use correct error for asset mismatch
        if (IStrategy(strategy).asset() != asset()) revert InvalidAsset();

        strategies.push(IStrategy(strategy));
        withdrawalQueue.push(IStrategy(strategy));
        isActiveStrategy[strategy] = true;

        emit StrategyAdded(strategy);
    }

    /// @notice Removes a strategy and withdraws all funds
    /// @param strategy Address of the strategy to remove
    function removeStrategy(address strategy) external onlyOwner {
        if (!isActiveStrategy[strategy]) revert StrategyNotActive();

        // Retire the strategy (withdraw all funds)
        IStrategy(strategy).retireStrategy();

        // Remove from active strategies
        isActiveStrategy[strategy] = false;

        // Remove from arrays
        _removeFromArray(strategies, strategy);
        _removeFromArray(withdrawalQueue, strategy);

        emit StrategyRemoved(strategy);
    }

    /// @notice Updates the withdrawal queue order
    /// @param newQueue New withdrawal queue order
    function setWithdrawalQueue(IStrategy[] calldata newQueue) external onlyOwner {
        if (newQueue.length != strategies.length) revert InvalidQueueLength();

        // Validate, check duplicates, and build event array in a single pass
        address[] memory queueAddresses = new address[](newQueue.length);
        for (uint256 i = 0; i < newQueue.length; i++) {
            address s = address(newQueue[i]);
            if (!isActiveStrategy[s]) revert StrategyNotActive();
            // Duplicate check — bounded by MAX_STRATEGIES = 20, so O(n²) is safe
            for (uint256 j = i + 1; j < newQueue.length; j++) {
                if (s == address(newQueue[j])) revert StrategyAlreadyActive();
            }
            queueAddresses[i] = s;
        }

        withdrawalQueue = newQueue;
        emit WithdrawalQueueUpdated(queueAddresses);
    }

    /*//////////////////////////////////////////////////////////////
                        HARVEST & COMPOUNDING
    //////////////////////////////////////////////////////////////*/

    /// @notice Harvests all strategies
    /// @dev Restricted to keeper or owner
    /// @return totalProfit Total profit harvested
    function harvestAll() external onlyKeeperOrOwner returns (uint256 totalProfit) {
        for (uint256 i = 0; i < strategies.length; i++) {
            uint256 profit = strategies[i].harvest();
            if (profit > 0) {
                totalProfit += profit;
                emit StrategyHarvested(address(strategies[i]), profit);
            }
        }

        // Collect performance fee as shares, not token transfer
        if (totalProfit > 0) {
            _collectPerformanceFee(totalProfit);
        }

        _collectManagementFee();
    }

    /// @notice Harvests a specific strategy
    /// @dev Restricted to keeper or owner
    /// @param strategyIndex Index of the strategy to harvest
    function harvest(uint256 strategyIndex) external onlyKeeperOrOwner returns (uint256 profit) {
        if (strategyIndex >= strategies.length) revert StrategyNotActive();

        profit = strategies[strategyIndex].harvest();

        if (profit > 0) {
            emit StrategyHarvested(address(strategies[strategyIndex]), profit);
            // Collect performance fee as shares
            _collectPerformanceFee(profit);
        }

        _collectManagementFee();
    }

    /*//////////////////////////////////////////////////////////////
                        ERC4626 OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @notice Returns total assets under management
    /// @return Total assets across vault and all strategies
    function totalAssets() public view override returns (uint256) {
        uint256 total = IERC20(asset()).balanceOf(address(this));

        for (uint256 i = 0; i < strategies.length; i++) {
            total += strategies[i].balanceOf();
        }

        return total;
    }

    /// @notice Deposit assets and receive vault shares
    function deposit(uint256 assets, address receiver)
        public
        override
        whenNotPaused
        nonReentrant
        returns (uint256 shares)
    {
        if (assets == 0) revert ZeroAmount();
        if (assets > maxDeposit(receiver)) revert DepositExceedsMax();

        shares = super.deposit(assets, receiver);

        _deployToStrategies();
    }

    /// @notice Mint exact shares by depositing assets
    function mint(uint256 shares, address receiver)
        public
        override
        whenNotPaused
        nonReentrant
        returns (uint256 assets)
    {
        if (shares == 0) revert ZeroAmount();

        assets = super.mint(shares, receiver);

        _deployToStrategies();
    }

    /// @notice Withdraw assets by burning shares
    function withdraw(uint256 assets, address receiver, address owner)
        public
        override
        nonReentrant
        returns (uint256 shares)
    {
        if (assets == 0) revert ZeroAmount();

        uint256 idle = IERC20(asset()).balanceOf(address(this));

        if (idle < assets) {
            _withdrawFromStrategies(assets - idle);
        }

        shares = super.withdraw(assets, receiver, owner);
    }

    /// @notice Redeem shares for assets
    function redeem(uint256 shares, address receiver, address owner)
        public
        override
        nonReentrant
        returns (uint256 assets)
    {
        if (shares == 0) revert ZeroAmount();

        assets = previewRedeem(shares);

        uint256 idle = IERC20(asset()).balanceOf(address(this));

        if (idle < assets) {
            _withdrawFromStrategies(assets - idle);
        }

        assets = super.redeem(shares, receiver, owner);
    }

    /*//////////////////////////////////////////////////////////////
                        FEE MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /// @notice Sets the performance fee
    function setPerformanceFee(uint256 newFee) external onlyOwner {
        if (newFee > MAX_PERFORMANCE_FEE) revert InvalidFee();
        performanceFee = newFee;
        emit PerformanceFeeUpdated(newFee);
    }

    /// @notice Sets the management fee
    function setManagementFee(uint256 newFee) external onlyOwner {
        if (newFee > MAX_MANAGEMENT_FEE) revert InvalidFee();
        _collectManagementFee();
        managementFee = newFee;
        emit ManagementFeeUpdated(newFee);
    }

    /// @notice Sets the fee collector address
    function setFeeCollector(address newFeeCollector) external onlyOwner {
        if (newFeeCollector == address(0)) revert ZeroAddress();
        feeCollector = newFeeCollector;
        emit FeeCollectorUpdated(newFeeCollector);
    }

    /// @notice Sets the keeper address
    function setKeeper(address newKeeper) external onlyOwner {
        if (newKeeper == address(0)) revert ZeroAddress();
        keeper = newKeeper;
        emit KeeperUpdated(newKeeper);
    }

    /*//////////////////////////////////////////////////////////////
                        EMERGENCY FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    /// @notice Emergency shutdown - withdraws all funds from strategies
    function emergencyShutdown() external onlyOwner {
        _pause();

        for (uint256 i = 0; i < strategies.length; i++) {
            strategies[i].emergencyWithdraw();
        }

        emit EmergencyShutdown();
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Deploys idle funds to strategies, keeping IDLE_BUFFER_BPS idle
    function _deployToStrategies() internal {
        uint256 idle = IERC20(asset()).balanceOf(address(this));

        uint256 minIdle = (totalAssets() * IDLE_BUFFER_BPS) / BPS_DIVISOR;
        if (idle <= minIdle) return;

        uint256 toDeployTotal = idle - minIdle;
        if (toDeployTotal == 0 || strategies.length == 0) return;

        uint256 perStrategy = toDeployTotal / strategies.length;

        for (uint256 i = 0; i < strategies.length; i++) {
            if (perStrategy > 0 && !strategies[i].isPaused()) {
                IERC20(asset()).forceApprove(address(strategies[i]), perStrategy);
                strategies[i].deposit(perStrategy);
            }
        }
    }

    /// @notice Withdraws from strategies in queue order
    function _withdrawFromStrategies(uint256 amount) internal {
        uint256 remaining = amount;

        for (uint256 i = 0; i < withdrawalQueue.length && remaining > 0; i++) {
            IStrategy strategy = withdrawalQueue[i];
            uint256 strategyBalance = strategy.balanceOf();

            if (strategyBalance == 0) continue;

            uint256 toWithdraw = remaining > strategyBalance ? strategyBalance : remaining;
            uint256 withdrawn = strategy.withdraw(toWithdraw);

            remaining -= withdrawn;
        }

        if (remaining > 0) revert WithdrawalFailed();
    }

    /// @notice Collect performance fee by minting shares to feeCollector.
    ///         This avoids taking tokens from idle vault reserves.
    ///         The fee is diluted from all existing shareholders proportionally.
    /// @param profit Profit amount reported by strategy (in asset units)
    function _collectPerformanceFee(uint256 profit) internal {
        if (performanceFee == 0 || profit == 0) return;

        uint256 feeAssets = (profit * performanceFee) / BPS_DIVISOR;
        if (feeAssets == 0) return;

        // Mint shares equivalent to feeAssets at current share price.
        // convertToShares uses totalAssets() which includes the profit,
        // so fee is correctly proportional to the actual gain.
        uint256 feeShares = convertToShares(feeAssets);
        if (feeShares > 0) {
            _mint(feeCollector, feeShares);
            emit PerformanceFeeCollected(feeShares, feeAssets);
        }
    }

    /// @notice Collect management fee as newly minted shares (time-weighted)
    function _collectManagementFee() internal {
        if (managementFee == 0) return;

        uint256 timeSinceLastFee = block.timestamp - lastFeeCollection;
        if (timeSinceLastFee == 0) return;

        uint256 totalShares = totalSupply();
        if (totalShares == 0) return;

        // Fee = totalShares * managementFee * timePassed / (BPS * 365 days)
        uint256 feeShares = (totalShares * managementFee * timeSinceLastFee)
            / (BPS_DIVISOR * 365 days);

        if (feeShares > 0) {
            _mint(feeCollector, feeShares);
            lastFeeCollection = block.timestamp;
            emit ManagementFeeCollected(feeShares);
        }
    }

    /// @notice Removes an element from a strategy array
    function _removeFromArray(IStrategy[] storage array, address element) internal {
        for (uint256 i = 0; i < array.length; i++) {
            if (address(array[i]) == element) {
                array[i] = array[array.length - 1];
                array.pop();
                break;
            }
        }
    }

    /*//////////////////////////////////////////////////////////////
                        VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function strategiesLength() external view returns (uint256) {
        return strategies.length;
    }

    function getStrategies() external view returns (IStrategy[] memory) {
        return strategies;
    }

    function getWithdrawalQueue() external view returns (IStrategy[] memory) {
        return withdrawalQueue;
    }

    /// @notice Returns strategy info at index
    function getStrategy(uint256 index)
        external
        view
        returns (
            address strategyAddress,
            string memory name,
            uint256 balance,
            uint256 apy,
            uint8 risk
        )
    {
        if (index >= strategies.length) revert StrategyNotActive();

        IStrategy strategy = strategies[index];
        return (
            address(strategy),
            strategy.name(),
            strategy.balanceOf(),
            strategy.estimatedApy(),
            strategy.riskLevel()
        );
    }
}
