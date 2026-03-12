// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {BaseStrategy} from "../src/strategies/BaseStrategy.sol";
import {LendingStrategy} from "../src/strategies/LendingStrategy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title SimpleMockERC20
/// @notice Simple ERC20 mock without transfer restrictions for testing strategies
// forge test --match-contract StrategyTest -vvv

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

/// @title MockLendingPool
/// @notice Mock lending pool for testing LendingStrategy
// forge test --match-contract MockLendingPool -vv
contract MockLendingPool {
    using SafeERC20 for IERC20;

    mapping(address => uint256) public supplied;
    IERC20 public immutable ASSET;
    MockRewardToken public immutable REWARD_TOKEN;

    constructor(address _asset, address _rewardToken) {
        ASSET = IERC20(_asset);
        REWARD_TOKEN = MockRewardToken(_rewardToken);
    }

    function supply(address, uint256 amount, address onBehalfOf, uint16) external {
        ASSET.safeTransferFrom(msg.sender, address(this), amount);
        supplied[onBehalfOf] += amount;

        // Mint reward tokens
        REWARD_TOKEN.mint(onBehalfOf, amount);
    }

    function withdraw(address, uint256 amount, address to) external returns (uint256) {
        if (amount == type(uint256).max) {
            amount = supplied[msg.sender];
        }

        supplied[msg.sender] -= amount;
        ASSET.safeTransfer(to, amount);

        // Burn reward tokens
        REWARD_TOKEN.burn(msg.sender, amount);

        return amount;
    }

    function getReserveData(address) external pure returns (
        uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint40
    ) {
        return (0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    }
}

/// @title MockRewardToken
/// @notice Mock aToken/cToken for testing
contract MockRewardToken is IERC20 {
    string public name = "Mock aToken";
    string public symbol = "aUSDC";
    uint8 public decimals = 6;

    address public immutable UNDERLYING_ASSET_ADDRESS;
    mapping(address => uint256) private _balances;
    uint256 private _totalSupply;

    constructor(address underlying) {
        UNDERLYING_ASSET_ADDRESS = underlying;
    }

    function totalSupply() external view override returns (uint256) {
        return _totalSupply;
    }

    function balanceOf(address account) external view override returns (uint256) {
        return _balances[account];
    }

    function transfer(address, uint256) external pure override returns (bool) {
        return true;
    }

    function allowance(address, address) external pure override returns (uint256) {
        return 0;
    }

    function approve(address, uint256) external pure override returns (bool) {
        return true;
    }

    function transferFrom(address, address, uint256) external pure override returns (bool) {
        return true;
    }

    function mint(address to, uint256 amount) external {
        _balances[to] += amount;
        _totalSupply += amount;
    }

    function burn(address from, uint256 amount) external {
        _balances[from] -= amount;
        _totalSupply -= amount;
    }
}

/// @title ConcreteStrategy
/// @notice Concrete implementation of BaseStrategy for testing
/// @dev Keeps tokens as idle (balanceOfWant), doesn't actually deploy to any pool
contract ConcreteStrategy is BaseStrategy {
    uint256 public depositCount;
    uint256 public withdrawCount;
    uint256 public harvestCount;

    constructor(address _vault, address _want, address _keeper)
        BaseStrategy(_vault, _want, _keeper, "Concrete Test Strategy")
    {}

    /// @notice No tokens are deployed to any pool (all idle)
    function balanceOfPool() public pure override returns (uint256) {
        return 0;
    }

    function estimatedApy() external pure override returns (uint256) {
        return 500; // 5%
    }

    function riskLevel() external pure override returns (uint8) {
        return 0; // Low
    }

    function _deposit(uint256) internal override {
        // Tokens are already transferred to this contract by BaseStrategy
        // Just count the deposit
        depositCount++;
    }

    function _withdraw(uint256 amount) internal override returns (uint256) {
        // Tokens are idle in this contract, just return the amount
        withdrawCount++;
        return amount;
    }

    function _harvest() internal override returns (uint256) {
        // Simulate 1% profit by minting new tokens
        uint256 currentBalance = WANT.balanceOf(address(this));
        uint256 profit = currentBalance / 100;
        if (profit > 0) {
            SimpleMockERC20(address(WANT)).mint(address(this), profit);
        }
        harvestCount++;
        return profit;
    }

    function _emergencyWithdraw() internal override {
        // Nothing to do - tokens are already idle in this contract
    }
}

/// @title Strategy Test Suite
/// @notice Comprehensive test suite for strategies
contract StrategyTest is Test {
    SimpleMockERC20 public usdc;
    ConcreteStrategy public strategy;
    MockLendingPool public lendingPool;
    MockRewardToken public rewardToken;
    LendingStrategy public lendingStrategy;

    address public vault;
    address public keeper;
    address public user;
    address public unauthorized;

    uint256 public constant INITIAL_BALANCE = 1_000_000 * 10**6;

    function setUp() public {
        vault = address(this);
        keeper = makeAddr("keeper");
        user = makeAddr("user");
        unauthorized = makeAddr("unauthorized");

        // Deploy simple mock USDC (no transfer restrictions)
        usdc = new SimpleMockERC20("USD Coin", "USDC", 6);

        // Deploy concrete strategy
        strategy = new ConcreteStrategy(vault, address(usdc), keeper);

        // Deploy lending pool and reward token
        rewardToken = new MockRewardToken(address(usdc));
        lendingPool = new MockLendingPool(address(usdc), address(rewardToken));

        // Deploy lending strategy
        lendingStrategy = new LendingStrategy(
            vault,
            address(usdc),
            keeper,
            address(lendingPool),
            address(rewardToken),
            "Aerodrome",
            434,
            1
        );

        // Mint USDC
        usdc.mint(vault, INITIAL_BALANCE);
    }

    /*//////////////////////////////////////////////////////////////
                        BASE STRATEGY TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Strategy_BasicInfo -vvv
    function test_Strategy_BasicInfo() public view {
        assertEq(strategy.asset(), address(usdc));
        assertEq(strategy.vault(), vault);
        assertEq(strategy.keeper(), keeper);
        assertEq(strategy.name(), "Concrete Test Strategy");
        assertEq(strategy.estimatedApy(), 500);
        assertEq(strategy.riskLevel(), 0);
    }

    // forge test --match-test test_Strategy_Deposit -vvv
    function test_Strategy_Deposit() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        assertEq(strategy.balanceOf(), amount);
        // In ConcreteStrategy, tokens are kept idle (not deployed to pool)
        assertEq(strategy.balanceOfWant(), amount);
        assertEq(strategy.balanceOfPool(), 0);
        assertEq(strategy.depositCount(), 1);
    }

    // forge test --match-test test_Strategy_Withdraw -vvv
    function test_Strategy_Withdraw() public {
        uint256 depositAmount = 10_000 * 10**6;
        uint256 withdrawAmount = 5_000 * 10**6;

        usdc.approve(address(strategy), depositAmount);
        strategy.deposit(depositAmount);

        uint256 balanceBefore = usdc.balanceOf(vault);
        uint256 withdrawn = strategy.withdraw(withdrawAmount);
        uint256 balanceAfter = usdc.balanceOf(vault);

        assertEq(withdrawn, withdrawAmount);
        assertEq(balanceAfter - balanceBefore, withdrawAmount);
        assertEq(strategy.withdrawCount(), 1);
    }

    // forge test --match-test test_Strategy_Harvest -vvv
    function test_Strategy_Harvest() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        uint256 profit = strategy.harvest();

        assertGt(profit, 0);
        assertGt(strategy.balanceOf(), amount);
        assertEq(strategy.harvestCount(), 1);
        assertEq(strategy.lastHarvest(), block.timestamp);
    }

    // forge test --match-test test_Strategy_EmergencyWithdraw -vvv
    function test_Strategy_EmergencyWithdraw() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        uint256 balanceBefore = usdc.balanceOf(vault);
        strategy.emergencyWithdraw();
        uint256 balanceAfter = usdc.balanceOf(vault);

        assertGt(balanceAfter, balanceBefore);
        assertEq(strategy.balanceOfPool(), 0);
    }

    // forge test --match-test test_Strategy_RetireStrategy -vvv
    function test_Strategy_RetireStrategy() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        uint256 balanceBefore = usdc.balanceOf(vault);
        strategy.retireStrategy();
        uint256 balanceAfter = usdc.balanceOf(vault);

        assertGt(balanceAfter, balanceBefore);
        assertTrue(strategy.paused());
    }

    /*//////////////////////////////////////////////////////////////
                        ACCESS CONTROL TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_RevertWhen_UnauthorizedDeposit -vvv
    function test_RevertWhen_UnauthorizedDeposit() public {
        vm.prank(unauthorized);
        vm.expectRevert(BaseStrategy.OnlyVault.selector);
        strategy.deposit(1000);
    }

    // forge test --match-test test_RevertWhen_UnauthorizedWithdraw -vvv
    function test_RevertWhen_UnauthorizedWithdraw() public {
        vm.prank(unauthorized);
        vm.expectRevert(BaseStrategy.OnlyVault.selector);
        strategy.withdraw(1000);
    }

    // forge test --match-test test_Harvest_ByKeeper -vvv
    function test_Harvest_ByKeeper() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        vm.prank(keeper);
        uint256 profit = strategy.harvest();

        assertGt(profit, 0);
    }

    // forge test --match-test test_RevertWhen_UnauthorizedHarvest -vvv
    function test_RevertWhen_UnauthorizedHarvest() public {
        vm.prank(unauthorized);
        vm.expectRevert(BaseStrategy.OnlyVaultOrKeeper.selector);
        strategy.harvest();
    }

    /*//////////////////////////////////////////////////////////////
                        PAUSE/UNPAUSE TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Pause -vvv
    function test_Pause() public {
        strategy.pause();
        assertTrue(strategy.paused());
    }

    // forge test --match-test test_Unpause -vvv
    function test_Unpause() public {
        strategy.pause();
        strategy.unpause();
        assertFalse(strategy.paused());
    }

    // forge test --match-test test_RevertWhen_DepositWhilePaused -vvv
    function test_RevertWhen_DepositWhilePaused() public {
        strategy.pause();

        usdc.approve(address(strategy), 1000);
        vm.expectRevert();
        strategy.deposit(1000);
    }

    // forge test --match-test test_HarvestWhilePaused_ReturnsZero -vvv
    function test_HarvestWhilePaused_ReturnsZero() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        strategy.pause();
        uint256 profit = strategy.harvest();

        assertEq(profit, 0);
    }

    /*//////////////////////////////////////////////////////////////
                        LENDING STRATEGY TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_LendingStrategy_Info -vvv
    function test_LendingStrategy_Info() public view {
        assertEq(lendingStrategy.name(), "Supply Aerodrome");
        assertEq(lendingStrategy.estimatedApy(), 434);
        assertEq(lendingStrategy.riskLevel(), 1);
        assertEq(lendingStrategy.protocolName(), "Aerodrome");
    }

    // forge test --match-test test_LendingStrategy_Deposit -vvv
    function test_LendingStrategy_Deposit() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(lendingStrategy), amount);
        lendingStrategy.deposit(amount);

        assertEq(lendingStrategy.balanceOfPool(), amount);
        assertEq(rewardToken.balanceOf(address(lendingStrategy)), amount);
    }

    // forge test --match-test test_LendingStrategy_Withdraw -vvv
    function test_LendingStrategy_Withdraw() public {
        uint256 depositAmount = 10_000 * 10**6;
        uint256 withdrawAmount = 5_000 * 10**6;

        usdc.approve(address(lendingStrategy), depositAmount);
        lendingStrategy.deposit(depositAmount);

        uint256 withdrawn = lendingStrategy.withdraw(withdrawAmount);

        assertEq(withdrawn, withdrawAmount);
        assertEq(lendingStrategy.balanceOfPool(), depositAmount - withdrawAmount);
    }

    // forge test --match-test test_LendingStrategy_EmergencyWithdraw -vvv
    function test_LendingStrategy_EmergencyWithdraw() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(lendingStrategy), amount);
        lendingStrategy.deposit(amount);

        lendingStrategy.emergencyWithdraw();

        assertEq(lendingStrategy.balanceOfPool(), 0);
    }

    // forge test --match-test test_LendingStrategy_UpdateAPY -vvv
    function test_LendingStrategy_UpdateAPY() public {
        uint256 newApy = 500;
        lendingStrategy.updateApy(newApy);
        assertEq(lendingStrategy.estimatedApy(), newApy);
    }

    // forge test --match-test test_LendingStrategy_UpdateRiskLevel -vvv
    function test_LendingStrategy_UpdateRiskLevel() public {
        uint8 newRisk = 2;
        lendingStrategy.updateRiskLevel(newRisk);
        assertEq(lendingStrategy.riskLevel(), newRisk);
    }

    /*//////////////////////////////////////////////////////////////
                        EDGE CASES
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_RevertWhen_DepositZero -vvv
    function test_RevertWhen_DepositZero() public {
        vm.expectRevert(BaseStrategy.ZeroAmount.selector);
        strategy.deposit(0);
    }

    // forge test --match-test test_RevertWhen_WithdrawZero -vvv
    function test_RevertWhen_WithdrawZero() public {
        vm.expectRevert(BaseStrategy.ZeroAmount.selector);
        strategy.withdraw(0);
    }

    // forge test --match-test test_WithdrawMoreThanBalance -vvv
    function test_WithdrawMoreThanBalance() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        vm.expectRevert(BaseStrategy.InsufficientBalance.selector);
        strategy.withdraw(amount * 2);
    }

    // forge test --match-test test_MultipleDeposits -vvv
    function test_MultipleDeposits() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount * 3);

        strategy.deposit(amount);
        strategy.deposit(amount);
        strategy.deposit(amount);

        assertEq(strategy.balanceOf(), amount * 3);
        assertEq(strategy.depositCount(), 3);
    }

    // forge test --match-test test_MultipleHarvests -vvv
    function test_MultipleHarvests() public {
        uint256 amount = 10_000 * 10**6;

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        uint256 profit1 = strategy.harvest();
        uint256 profit2 = strategy.harvest();
        uint256 profit3 = strategy.harvest();

        assertGt(profit1, 0);
        assertGt(profit2, 0);
        assertGt(profit3, 0);
        assertEq(strategy.harvestCount(), 3);
    }

    /*//////////////////////////////////////////////////////////////
                        FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test testFuzz_Deposit -vvv
    function testFuzz_Deposit(uint96 amount) public {
        vm.assume(amount > 10**6 && amount < INITIAL_BALANCE);

        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        assertEq(strategy.balanceOf(), amount);
    }

    // forge test --match-test testFuzz_DepositWithdraw -vvv
    function testFuzz_DepositWithdraw(uint96 depositAmount, uint96 withdrawAmount) public {
        vm.assume(depositAmount > 10**6 && depositAmount < INITIAL_BALANCE);
        vm.assume(withdrawAmount > 0 && withdrawAmount <= depositAmount);

        usdc.approve(address(strategy), depositAmount);
        strategy.deposit(depositAmount);

        uint256 withdrawn = strategy.withdraw(withdrawAmount);

        assertEq(withdrawn, withdrawAmount);
        assertEq(strategy.balanceOf(), depositAmount - withdrawAmount);
    }

    // forge test --match-test testFuzz_MultipleHarvests -vvv
    function testFuzz_MultipleHarvests(uint8 harvestCount) public {
        vm.assume(harvestCount > 0 && harvestCount < 10);

        uint256 amount = 10_000 * 10**6;
        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        for (uint256 i = 0; i < harvestCount; i++) {
            strategy.harvest();
        }

        assertEq(strategy.harvestCount(), harvestCount);
        assertGt(strategy.balanceOf(), amount);
    }

    /*//////////////////////////////////////////////////////////////
                        INTEGRATION TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Integration_DepositHarvestWithdraw -vvv
    function test_Integration_DepositHarvestWithdraw() public {
        uint256 amount = 100_000 * 10**6;

        // Deposit
        usdc.approve(address(strategy), amount);
        strategy.deposit(amount);

        // Harvest multiple times
        strategy.harvest();
        skip(1 days);
        strategy.harvest();
        skip(1 days);
        strategy.harvest();

        // Withdraw all
        uint256 finalBalance = strategy.balanceOf();
        uint256 withdrawn = strategy.withdraw(finalBalance);

        assertGt(withdrawn, amount); // Should have profit
        assertEq(strategy.balanceOf(), 0);
    }

    // forge test --match-test test_Integration_LendingStrategy_FullCycle -vvv
    function test_Integration_LendingStrategy_FullCycle() public {
        uint256 amount = 50_000 * 10**6;

        // Deposit
        usdc.approve(address(lendingStrategy), amount);
        lendingStrategy.deposit(amount);

        assertEq(lendingStrategy.balanceOfPool(), amount);

        // Withdraw partial
        lendingStrategy.withdraw(amount / 2);
        assertEq(lendingStrategy.balanceOfPool(), amount / 2);

        // Withdraw remaining
        lendingStrategy.withdraw(amount / 2);
        assertEq(lendingStrategy.balanceOfPool(), 0);
    }

    /*//////////////////////////////////////////////////////////////
                    CONSTRUCTOR VALIDATION TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_RevertWhen_LendingStrategy_InvalidRiskLevel -vvv
    function test_RevertWhen_LendingStrategy_InvalidRiskLevel() public {
        vm.expectRevert(LendingStrategy.InvalidRiskLevel.selector);
        new LendingStrategy(
            vault,
            address(usdc),
            keeper,
            address(lendingPool),
            address(rewardToken),
            "TestProtocol",
            500,
            3 // invalid: only 0, 1, 2 allowed
        );
    }

    // forge test --match-test test_LendingStrategy_ValidRiskLevels -vvv
    function test_LendingStrategy_ValidRiskLevels() public {
        // riskLevel 0, 1, 2 are all valid
        for (uint8 r = 0; r <= 2; r++) {
            LendingStrategy s = new LendingStrategy(
                vault, address(usdc), keeper, address(lendingPool), address(rewardToken), "P", 100, r
            );
            assertEq(s.riskLevel(), r);
        }
    }

    // forge test --match-test test_LendingStrategy_UpdateApy_EmitsEvent -vvv
    function test_LendingStrategy_UpdateApy_EmitsEvent() public {
        vm.expectEmit(false, false, false, true);
        emit LendingStrategy.ApyUpdated(800);
        lendingStrategy.updateApy(800);
    }

    // forge test --match-test test_LendingStrategy_UpdateRiskLevel_EmitsEvent -vvv
    function test_LendingStrategy_UpdateRiskLevel_EmitsEvent() public {
        vm.expectEmit(false, false, false, true);
        emit LendingStrategy.RiskLevelUpdated(0);
        lendingStrategy.updateRiskLevel(0);
    }

    // forge test --match-test test_RevertWhen_LendingStrategy_UpdateRiskLevel_Invalid -vvv
    function test_RevertWhen_LendingStrategy_UpdateRiskLevel_Invalid() public {
        vm.expectRevert(LendingStrategy.InvalidRiskLevel.selector);
        lendingStrategy.updateRiskLevel(3);
    }

    // forge test --match-test test_Strategy_SetKeeper_EmitsEvent -vvv
    function test_Strategy_SetKeeper_EmitsEvent() public {
        address newKeeper = makeAddr("newKeeper");
        vm.expectEmit(true, false, false, false);
        emit BaseStrategy.KeeperUpdated(newKeeper);
        strategy.setKeeper(newKeeper);
        assertEq(strategy.keeper(), newKeeper);
    }

    // forge test --match-test test_RevertWhen_SetKeeperZeroAddress -vvv
    function test_RevertWhen_SetKeeperZeroAddress() public {
        vm.expectRevert(BaseStrategy.ZeroAddress.selector);
        strategy.setKeeper(address(0));
    }
}
