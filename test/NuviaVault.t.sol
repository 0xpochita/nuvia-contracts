// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {NuviaVault} from "../src/NuviaVault.sol";
import {IStrategy} from "../src/interfaces/IStrategy.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title SimpleMockERC20
/// @notice Simple ERC20 mock without transfer restrictions for testing vault

// forge test --match-contract NuviaVaultTest -vvv

contract SimpleMockERC20 is ERC20 {
    uint8 private _decimals;

    constructor(string memory name_, string memory symbol_, uint8 decimals_) ERC20(name_, symbol_) {
        _decimals = decimals_;
    }

    function decimals() public view override returns (uint8) {
        return _decimals;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external {
        _burn(from, amount);
    }
}

/// @title MockStrategy
/// @notice Mock strategy for testing


// forge test --match-contract MockStrategy -vv

contract MockStrategy is IStrategy {
    using SafeERC20 for IERC20;

    address public override asset;
    address public override vault;
    string public override name = "Mock Strategy";
    uint256 public override estimatedApy = 1000; // 10%
    uint8 public override riskLevel = 1; // Medium
    bool private _paused;

    uint256 private _balance;
    uint256 private _poolBalance;

    constructor(address _asset, address _vault) {
        asset = _asset;
        vault = _vault;
    }

    function balanceOf() external view override returns (uint256) {
        return _balance;
    }

    function balanceOfPool() external view override returns (uint256) {
        return _poolBalance;
    }

    function balanceOfWant() external view override returns (uint256) {
        return _balance - _poolBalance;
    }

    function deposit(uint256 amount) external override {
        IERC20(asset).safeTransferFrom(msg.sender, address(this), amount);
        _balance += amount;
        _poolBalance += amount;
        emit Deposited(amount);
    }

    function withdraw(uint256 amount) external override returns (uint256) {
        if (amount > _balance) amount = _balance;
        _balance -= amount;
        _poolBalance -= amount;
        IERC20(asset).safeTransfer(msg.sender, amount);
        emit Withdrawn(amount);
        return amount;
    }

    function harvest() external override returns (uint256) {
        // Simulate 1% profit by minting new tokens
        uint256 profit = _poolBalance / 100;
        if (profit > 0) {
            SimpleMockERC20(asset).mint(address(this), profit);
        }
        _balance += profit;
        _poolBalance += profit;
        emit Harvested(profit);
        return profit;
    }

    function emergencyWithdraw() external override {
        uint256 amount = _balance;
        _balance = 0;
        _poolBalance = 0;
        IERC20(asset).safeTransfer(vault, amount);
        emit EmergencyWithdraw(amount);
    }

    function retireStrategy() external override {
        uint256 amount = _balance;
        _balance = 0;
        _poolBalance = 0;
        IERC20(asset).safeTransfer(vault, amount);
    }

    function pause() external override {
        _paused = true;
    }

    function unpause() external override {
        _paused = false;
    }

    function isPaused() external view override returns (bool) {
        return _paused;
    }

    // Test helpers
    function setBalance(uint256 amount) external {
        _balance = amount;
        _poolBalance = amount;
    }

    function simulateProfit(uint256 profit) external {
        _balance += profit;
        _poolBalance += profit;
    }

    function simulateLoss(uint256 loss) external {
        if (loss > _balance) loss = _balance;
        _balance -= loss;
        _poolBalance -= loss;
    }
}

/// @title NuviaVault Test Suite
/// @notice Comprehensive test suite following Web3 industry standards
contract NuviaVaultTest is Test {
    NuviaVault public vault;
    SimpleMockERC20 public usdc;
    MockStrategy public strategy1;
    MockStrategy public strategy2;

    address public owner;
    address public feeCollector;
    address public user1;
    address public user2;
    address public keeper;

    uint256 public constant INITIAL_BALANCE = 1_000_000 * 10**6; // 1M USDC

    event StrategyAdded(address indexed strategy);
    event StrategyRemoved(address indexed strategy);
    event StrategyHarvested(address indexed strategy, uint256 profit);

    function setUp() public {
        owner = address(this);
        feeCollector = makeAddr("feeCollector");
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        keeper = makeAddr("keeper");

        // Deploy simple mock USDC (no transfer restrictions)
        usdc = new SimpleMockERC20("USD Coin", "USDC", 6);

        // Deploy vault
        vault = new NuviaVault(usdc, "Nuvia USDC Vault", "nvUSDC", feeCollector);

        // Deploy mock strategies
        strategy1 = new MockStrategy(address(usdc), address(vault));
        strategy2 = new MockStrategy(address(usdc), address(vault));

        // Mint USDC to users
        usdc.mint(user1, INITIAL_BALANCE);
        usdc.mint(user2, INITIAL_BALANCE);
    }

    /*//////////////////////////////////////////////////////////////
                        BASIC VAULT PROPERTIES
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_VaultBasicInfo -vvv
    function test_VaultBasicInfo() public view {
        assertEq(vault.name(), "Nuvia USDC Vault");
        assertEq(vault.symbol(), "nvUSDC");
        assertEq(vault.asset(), address(usdc));
        assertEq(vault.decimals(), 6);
        assertEq(vault.owner(), owner);
        assertEq(vault.feeCollector(), feeCollector);
    }

    // forge test --match-test test_InitialState -vvv
    function test_InitialState() public view {
        assertEq(vault.totalAssets(), 0);
        assertEq(vault.totalSupply(), 0);
        assertEq(vault.strategiesLength(), 0);
        assertEq(vault.performanceFee(), 1000); // 10%
        assertEq(vault.managementFee(), 200); // 2%
    }

    /*//////////////////////////////////////////////////////////////
                        DEPOSIT & WITHDRAW
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Deposit_FirstDepositor -vvv
    function test_Deposit_FirstDepositor() public {
        uint256 depositAmount = 10_000 * 10**6; // 10k USDC

        vm.startPrank(user1);
        usdc.approve(address(vault), depositAmount);

        uint256 shares = vault.deposit(depositAmount, user1);
        vm.stopPrank();

        assertEq(shares, depositAmount); // 1:1 ratio for first deposit
        assertEq(vault.balanceOf(user1), shares);
        assertEq(vault.totalAssets(), depositAmount);
        assertEq(vault.totalSupply(), shares);
    }

    // forge test --match-test test_Deposit_MultipleUsers -vvv
    function test_Deposit_MultipleUsers() public {
        uint256 amount1 = 10_000 * 10**6;
        uint256 amount2 = 5_000 * 10**6;

        // User1 deposits
        vm.startPrank(user1);
        usdc.approve(address(vault), amount1);
        vault.deposit(amount1, user1);
        vm.stopPrank();

        // User2 deposits
        vm.startPrank(user2);
        usdc.approve(address(vault), amount2);
        vault.deposit(amount2, user2);
        vm.stopPrank();

        assertEq(vault.totalAssets(), amount1 + amount2);
        assertGt(vault.balanceOf(user1), vault.balanceOf(user2));
    }

    // forge test --match-test test_Withdraw_PartialAmount -vvv
    function test_Withdraw_PartialAmount() public {
        uint256 depositAmount = 10_000 * 10**6;
        uint256 withdrawAmount = 5_000 * 10**6;

        vm.startPrank(user1);
        usdc.approve(address(vault), depositAmount);
        vault.deposit(depositAmount, user1);

        uint256 balanceBefore = usdc.balanceOf(user1);
        vault.withdraw(withdrawAmount, user1, user1);
        uint256 balanceAfter = usdc.balanceOf(user1);
        vm.stopPrank();

        assertEq(balanceAfter - balanceBefore, withdrawAmount);
        assertEq(vault.totalAssets(), depositAmount - withdrawAmount);
    }

    // forge test --match-test test_Withdraw_FullAmount -vvv
    function test_Withdraw_FullAmount() public {
        uint256 depositAmount = 10_000 * 10**6;

        vm.startPrank(user1);
        usdc.approve(address(vault), depositAmount);
        vault.deposit(depositAmount, user1);

        vault.withdraw(depositAmount, user1, user1);
        vm.stopPrank();

        assertEq(vault.balanceOf(user1), 0);
        assertEq(vault.totalAssets(), 0);
    }

    // forge test --match-test test_Mint -vvv
    function test_Mint() public {
        uint256 sharesToMint = 10_000 * 10**6;

        vm.startPrank(user1);
        usdc.approve(address(vault), type(uint256).max);
        uint256 assets = vault.mint(sharesToMint, user1);
        vm.stopPrank();

        assertEq(vault.balanceOf(user1), sharesToMint);
        assertEq(vault.totalAssets(), assets);
    }

    // forge test --match-test test_Redeem -vvv
    function test_Redeem() public {
        uint256 depositAmount = 10_000 * 10**6;

        vm.startPrank(user1);
        usdc.approve(address(vault), depositAmount);
        uint256 shares = vault.deposit(depositAmount, user1);

        uint256 balanceBefore = usdc.balanceOf(user1);
        vault.redeem(shares, user1, user1);
        uint256 balanceAfter = usdc.balanceOf(user1);
        vm.stopPrank();

        assertEq(balanceAfter - balanceBefore, depositAmount);
        assertEq(vault.balanceOf(user1), 0);
    }

    // forge test --match-test test_RevertWhen_DepositZero -vvv
    function test_RevertWhen_DepositZero() public {
        vm.startPrank(user1);
        usdc.approve(address(vault), 1000);

        vm.expectRevert(NuviaVault.ZeroAmount.selector);
        vault.deposit(0, user1);
        vm.stopPrank();
    }

    // forge test --match-test test_RevertWhen_WithdrawZero -vvv
    function test_RevertWhen_WithdrawZero() public {
        vm.prank(user1);
        vm.expectRevert(NuviaVault.ZeroAmount.selector);
        vault.withdraw(0, user1, user1);
    }

    /*//////////////////////////////////////////////////////////////
                        STRATEGY MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_AddStrategy -vvv
    function test_AddStrategy() public {
        vm.expectEmit(true, false, false, false);
        emit StrategyAdded(address(strategy1));

        vault.addStrategy(address(strategy1));

        assertEq(vault.strategiesLength(), 1);
        assertTrue(vault.isActiveStrategy(address(strategy1)));
    }

    // forge test --match-test test_AddMultipleStrategies -vvv
    function test_AddMultipleStrategies() public {
        vault.addStrategy(address(strategy1));
        vault.addStrategy(address(strategy2));

        assertEq(vault.strategiesLength(), 2);
        assertTrue(vault.isActiveStrategy(address(strategy1)));
        assertTrue(vault.isActiveStrategy(address(strategy2)));
    }

    // forge test --match-test test_RemoveStrategy -vvv
    function test_RemoveStrategy() public {
        vault.addStrategy(address(strategy1));

        // Deposit some funds
        vm.startPrank(user1);
        usdc.approve(address(vault), 10_000 * 10**6);
        vault.deposit(10_000 * 10**6, user1);
        vm.stopPrank();

        vm.expectEmit(true, false, false, false);
        emit StrategyRemoved(address(strategy1));

        vault.removeStrategy(address(strategy1));

        assertEq(vault.strategiesLength(), 0);
        assertFalse(vault.isActiveStrategy(address(strategy1)));
    }

    // forge test --match-test test_RevertWhen_AddStrategyZeroAddress -vvv
    function test_RevertWhen_AddStrategyZeroAddress() public {
        vm.expectRevert(NuviaVault.ZeroAddress.selector);
        vault.addStrategy(address(0));
    }

    // forge test --match-test test_RevertWhen_AddDuplicateStrategy -vvv
    function test_RevertWhen_AddDuplicateStrategy() public {
        vault.addStrategy(address(strategy1));

        vm.expectRevert(NuviaVault.StrategyAlreadyActive.selector);
        vault.addStrategy(address(strategy1));
    }

    // forge test --match-test test_RevertWhen_RemoveInactiveStrategy -vvv
    function test_RevertWhen_RemoveInactiveStrategy() public {
        vm.expectRevert(NuviaVault.StrategyNotActive.selector);
        vault.removeStrategy(address(strategy1));
    }

    // forge test --match-test test_RevertWhen_NonOwnerAddsStrategy -vvv
    function test_RevertWhen_NonOwnerAddsStrategy() public {
        vm.prank(user1);
        vm.expectRevert();
        vault.addStrategy(address(strategy1));
    }

    // forge test --match-test test_SetWithdrawalQueue -vvv
    function test_SetWithdrawalQueue() public {
        vault.addStrategy(address(strategy1));
        vault.addStrategy(address(strategy2));

        IStrategy[] memory newQueue = new IStrategy[](2);
        newQueue[0] = IStrategy(address(strategy2));
        newQueue[1] = IStrategy(address(strategy1));

        vault.setWithdrawalQueue(newQueue);

        IStrategy[] memory q = vault.getWithdrawalQueue();
        assertEq(address(q[0]), address(strategy2));
        assertEq(address(q[1]), address(strategy1));
    }

    // forge test --match-test test_RevertWhen_SetWithdrawalQueue_Duplicate -vvv
    function test_RevertWhen_SetWithdrawalQueue_Duplicate() public {
        vault.addStrategy(address(strategy1));
        vault.addStrategy(address(strategy2));

        IStrategy[] memory newQueue = new IStrategy[](2);
        newQueue[0] = IStrategy(address(strategy1));
        newQueue[1] = IStrategy(address(strategy1)); // duplicate!

        vm.expectRevert(NuviaVault.StrategyAlreadyActive.selector);
        vault.setWithdrawalQueue(newQueue);
    }

    // forge test --match-test test_SetKeeper -vvv
    function test_SetKeeper() public {
        address newKeeper = makeAddr("newKeeper");
        vault.setKeeper(newKeeper);
        assertEq(vault.keeper(), newKeeper);
    }

    // forge test --match-test test_RevertWhen_SetKeeperZeroAddress -vvv
    function test_RevertWhen_SetKeeperZeroAddress() public {
        vm.expectRevert(NuviaVault.ZeroAddress.selector);
        vault.setKeeper(address(0));
    }

    // forge test --match-test test_RevertWhen_NonKeeperHarvestAll -vvv
    function test_RevertWhen_NonKeeperHarvestAll() public {
        vm.prank(user1);
        vm.expectRevert(NuviaVault.Unauthorized.selector);
        vault.harvestAll();
    }

    // forge test --match-test test_RevertWhen_NonKeeperHarvest -vvv
    function test_RevertWhen_NonKeeperHarvest() public {
        vault.addStrategy(address(strategy1));
        vm.prank(user1);
        vm.expectRevert(NuviaVault.Unauthorized.selector);
        vault.harvest(0);
    }

    // forge test --match-test test_KeeperCanHarvest -vvv
    function test_KeeperCanHarvest() public {
        vault.addStrategy(address(strategy1));
        vault.setKeeper(keeper);

        vm.startPrank(user1);
        usdc.approve(address(vault), 100_000 * 10**6);
        vault.deposit(100_000 * 10**6, user1);
        vm.stopPrank();

        vm.prank(keeper);
        uint256 profit = vault.harvestAll();
        assertGt(profit, 0);
    }

    /*//////////////////////////////////////////////////////////////
                        HARVEST & COMPOUNDING
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_HarvestSingleStrategy -vvv
    function test_HarvestSingleStrategy() public {
        vault.addStrategy(address(strategy1));

        // Deposit
        vm.startPrank(user1);
        usdc.approve(address(vault), 100_000 * 10**6);
        vault.deposit(100_000 * 10**6, user1);
        vm.stopPrank();

        // Wait for deployment to strategy
        skip(1 days);

        // Harvest
        uint256 profit = vault.harvest(0);

        assertGt(profit, 0);
        assertGt(vault.totalAssets(), 100_000 * 10**6);
    }

    // forge test --match-test test_HarvestAll -vvv
    function test_HarvestAll() public {
        vault.addStrategy(address(strategy1));
        vault.addStrategy(address(strategy2));

        // Deposit
        vm.startPrank(user1);
        usdc.approve(address(vault), 100_000 * 10**6);
        vault.deposit(100_000 * 10**6, user1);
        vm.stopPrank();

        skip(1 days);

        // Harvest all
        uint256 totalProfit = vault.harvestAll();

        assertGt(totalProfit, 0);
    }

    // forge test --match-test test_PerformanceFeeCollection -vvv
    function test_PerformanceFeeCollection() public {
        vault.addStrategy(address(strategy1));

        vm.startPrank(user1);
        usdc.approve(address(vault), 100_000 * 10**6);
        vault.deposit(100_000 * 10**6, user1);
        vm.stopPrank();

        // [C-01] Performance fee is now minted as shares, not token transfer
        uint256 feeCollectorSharesBefore = vault.balanceOf(feeCollector);

        // Simulate profit and harvest
        skip(1 days);
        vault.harvest(0);

        uint256 feeCollectorSharesAfter = vault.balanceOf(feeCollector);

        // Fee shares should be minted to feeCollector
        assertGt(feeCollectorSharesAfter, feeCollectorSharesBefore);
    }

    // forge test --match-test test_ManagementFeeCollection -vvv
    function test_ManagementFeeCollection() public {
        vm.startPrank(user1);
        usdc.approve(address(vault), 100_000 * 10**6);
        vault.deposit(100_000 * 10**6, user1);
        vm.stopPrank();

        uint256 feeCollectorSharesBefore = vault.balanceOf(feeCollector);

        // Skip 1 year
        skip(365 days);

        // Trigger fee collection via harvest
        vault.harvestAll();

        uint256 feeCollectorSharesAfter = vault.balanceOf(feeCollector);

        // Management fee shares should be minted
        assertGt(feeCollectorSharesAfter, feeCollectorSharesBefore);
    }

    /*//////////////////////////////////////////////////////////////
                        FEE MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_SetPerformanceFee -vvv
    function test_SetPerformanceFee() public {
        uint256 newFee = 1500; // 15%
        vault.setPerformanceFee(newFee);
        assertEq(vault.performanceFee(), newFee);
    }

    // forge test --match-test test_SetManagementFee -vvv
    function test_SetManagementFee() public {
        uint256 newFee = 100; // 1%
        vault.setManagementFee(newFee);
        assertEq(vault.managementFee(), newFee);
    }

    // forge test --match-test test_SetFeeCollector -vvv
    function test_SetFeeCollector() public {
        address newCollector = makeAddr("newCollector");
        vault.setFeeCollector(newCollector);
        assertEq(vault.feeCollector(), newCollector);
    }

    // forge test --match-test test_RevertWhen_PerformanceFeeTooHigh -vvv
    function test_RevertWhen_PerformanceFeeTooHigh() public {
        vm.expectRevert(NuviaVault.InvalidFee.selector);
        vault.setPerformanceFee(2001); // >20%
    }

    // forge test --match-test test_RevertWhen_ManagementFeeTooHigh -vvv
    function test_RevertWhen_ManagementFeeTooHigh() public {
        vm.expectRevert(NuviaVault.InvalidFee.selector);
        vault.setManagementFee(201); // >2%
    }

    /*//////////////////////////////////////////////////////////////
                        EMERGENCY FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Pause -vvv
    function test_Pause() public {
        vault.pause();
        assertTrue(vault.paused());

        vm.startPrank(user1);
        usdc.approve(address(vault), 1000);
        vm.expectRevert();
        vault.deposit(1000, user1);
        vm.stopPrank();
    }

    // forge test --match-test test_Unpause -vvv
    function test_Unpause() public {
        vault.pause();
        vault.unpause();
        assertFalse(vault.paused());

        vm.startPrank(user1);
        usdc.approve(address(vault), 1000 * 10**6);
        vault.deposit(1000 * 10**6, user1);
        vm.stopPrank();

        assertGt(vault.balanceOf(user1), 0);
    }

    // forge test --match-test test_EmergencyShutdown -vvv
    function test_EmergencyShutdown() public {
        vault.addStrategy(address(strategy1));

        vm.startPrank(user1);
        usdc.approve(address(vault), 10_000 * 10**6);
        vault.deposit(10_000 * 10**6, user1);
        vm.stopPrank();

        vault.emergencyShutdown();

        assertTrue(vault.paused());
        // All funds should be withdrawn from strategies
    }

    /*//////////////////////////////////////////////////////////////
                        INTEGRATION TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Integration_FullCycle -vvv
    function test_Integration_FullCycle() public {
        // 1. Add strategy
        vault.addStrategy(address(strategy1));

        // 2. User deposits
        vm.startPrank(user1);
        usdc.approve(address(vault), 100_000 * 10**6);
        uint256 shares = vault.deposit(100_000 * 10**6, user1);
        vm.stopPrank();

        // 3. Harvest
        skip(1 days);
        vault.harvest(0);

        // 4. User withdraws (should have profit)
        vm.prank(user1);
        uint256 assets = vault.redeem(shares, user1, user1);

        assertGt(assets, 100_000 * 10**6); // Profit!
    }

    // forge test --match-test test_Integration_MultiStrategyAllocation -vvv
    function test_Integration_MultiStrategyAllocation() public {
        vault.addStrategy(address(strategy1));
        vault.addStrategy(address(strategy2));

        vm.startPrank(user1);
        usdc.approve(address(vault), 200_000 * 10**6);
        vault.deposit(200_000 * 10**6, user1);
        vm.stopPrank();

        // Funds should be distributed to strategies
        assertGt(strategy1.balanceOf(), 0);
        assertGt(strategy2.balanceOf(), 0);
    }

    /*//////////////////////////////////////////////////////////////
                        FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test testFuzz_Deposit -vvv
    function testFuzz_Deposit(uint96 amount) public {
        vm.assume(amount > 10**6 && amount < INITIAL_BALANCE);

        vm.startPrank(user1);
        usdc.approve(address(vault), amount);
        uint256 shares = vault.deposit(amount, user1);
        vm.stopPrank();

        assertEq(vault.balanceOf(user1), shares);
        assertEq(vault.totalAssets(), amount);
    }

    // forge test --match-test testFuzz_DepositWithdraw -vvv
    function testFuzz_DepositWithdraw(uint96 depositAmount, uint96 withdrawAmount) public {
        vm.assume(depositAmount > 10**6 && depositAmount < INITIAL_BALANCE);
        vm.assume(withdrawAmount > 0 && withdrawAmount <= depositAmount);

        vm.startPrank(user1);
        usdc.approve(address(vault), depositAmount);
        vault.deposit(depositAmount, user1);

        vault.withdraw(withdrawAmount, user1, user1);
        vm.stopPrank();

        assertEq(vault.totalAssets(), depositAmount - withdrawAmount);
    }

    /*//////////////////////////////////////////////////////////////
                        VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_GetStrategy -vvv
    function test_GetStrategy() public {
        vault.addStrategy(address(strategy1));

        (
            address strategyAddress,
            string memory strategyName,
            uint256 balance,
            uint256 apy,
            uint8 risk
        ) = vault.getStrategy(0);

        assertEq(strategyAddress, address(strategy1));
        assertEq(strategyName, "Mock Strategy");
        assertEq(balance, 0); // No deposits yet
        assertEq(apy, 1000);
        assertEq(risk, 1);
    }

    // forge test --match-test test_GetStrategies -vvv
    function test_GetStrategies() public {
        vault.addStrategy(address(strategy1));
        vault.addStrategy(address(strategy2));

        IStrategy[] memory strategies = vault.getStrategies();

        assertEq(strategies.length, 2);
        assertEq(address(strategies[0]), address(strategy1));
        assertEq(address(strategies[1]), address(strategy2));
    }

    // forge test --match-test test_TotalAssets_WithStrategies -vvv
    function test_TotalAssets_WithStrategies() public {
        vault.addStrategy(address(strategy1));

        vm.startPrank(user1);
        usdc.approve(address(vault), 100_000 * 10**6);
        vault.deposit(100_000 * 10**6, user1);
        vm.stopPrank();

        uint256 totalAssets = vault.totalAssets();

        assertEq(totalAssets, 100_000 * 10**6);
    }
}
