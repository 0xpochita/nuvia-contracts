// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {MockUSDC} from "../src/MockToken/MockUSDC.sol";
import {MockcbBTC} from "../src/MockToken/MockcbBtc.sol";
import {MockcbETH} from "../src/MockToken/MockcbEth.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title MockToken Test Suite
/// @notice Comprehensive test suite following Web3 industry standards
/// @dev Tests cover: access control, mint/burn, transfer restrictions, events, edge cases

// forge test --match-contract MockTokenTest -vvv

contract MockTokenTest is Test {
    using SafeERC20 for IERC20;

    MockUSDC public usdc;
    MockcbBTC public cbBtc;
    MockcbETH public cbEth;

    address public owner;
    address public nuviaVault;
    address public protocol;
    address public feeReceiver;
    address public user1;
    address public user2;
    address public unauthorizedUser;

    // Events to test
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    function setUp() public {
        // Setup test addresses
        owner = address(this);
        nuviaVault = makeAddr("nuviaVault");
        protocol = makeAddr("protocol");
        feeReceiver = makeAddr("feeReceiver");
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        unauthorizedUser = makeAddr("unauthorizedUser");

        // Deploy contracts
        usdc = new MockUSDC();
        cbBtc = new MockcbBTC();
        cbEth = new MockcbETH();

        // Configure contracts
        _configureToken(address(usdc));
        _configureTokenBtc(address(cbBtc));
        _configureTokenEth(address(cbEth));
    }

    function _configureToken(address token) internal {
        MockUSDC(token).setNuviaVault(nuviaVault);
        MockUSDC(token).setProtocol(protocol);
        MockUSDC(token).setFeeReceiver(feeReceiver);
    }

    function _configureTokenBtc(address token) internal {
        MockcbBTC(token).setNuviaVault(nuviaVault);
        MockcbBTC(token).setCoreContract(protocol);
        MockcbBTC(token).setFeeTreasury(feeReceiver);
    }

    function _configureTokenEth(address token) internal {
        MockcbETH(token).setNuviaVault(nuviaVault);
        MockcbETH(token).setMainContract(protocol);
        MockcbETH(token).setFeeManager(feeReceiver);
    }

    /*//////////////////////////////////////////////////////////////
                            BASIC PROPERTIES
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Decimals -vvv
    function test_Decimals() public view {
        assertEq(usdc.decimals(), 6, "USDC should have 6 decimals");
        assertEq(cbBtc.decimals(), 8, "cbBTC should have 8 decimals");
        assertEq(cbEth.decimals(), 18, "cbETH should have 18 decimals");
    }

    // forge test --match-test test_NameAndSymbol -vvv
    function test_NameAndSymbol() public view {
        assertEq(usdc.name(), "MockUSDC");
        assertEq(usdc.symbol(), "USDC");

        assertEq(cbBtc.name(), "MockcbBTC");
        assertEq(cbBtc.symbol(), "cbBTC");

        assertEq(cbEth.name(), "MockcbETH");
        assertEq(cbEth.symbol(), "cbETH");
    }

    // forge test --match-test test_InitialSupply -vvv
    function test_InitialSupply() public view {
        assertEq(usdc.totalSupply(), 0);
        assertEq(cbBtc.totalSupply(), 0);
        assertEq(cbEth.totalSupply(), 0);
    }

    /*//////////////////////////////////////////////////////////////
                        ACCESS CONTROL - OWNERSHIP
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_OwnershipInitialized -vvv
    function test_OwnershipInitialized() public view {
        assertEq(usdc.owner(), owner);
        assertEq(cbBtc.owner(), owner);
        assertEq(cbEth.owner(), owner);
    }

    // forge test --match-test test_RevertWhen_NonOwnerSetsNuviaVault -vvv
    function test_RevertWhen_NonOwnerSetsNuviaVault() public {
        vm.prank(unauthorizedUser);
        vm.expectRevert();
        usdc.setNuviaVault(makeAddr("newVault"));
    }

    // forge test --match-test test_RevertWhen_NonOwnerSetsProtocol -vvv
    function test_RevertWhen_NonOwnerSetsProtocol() public {
        vm.prank(unauthorizedUser);
        vm.expectRevert();
        usdc.setProtocol(makeAddr("newProtocol"));
    }

    // forge test --match-test test_RevertWhen_NonOwnerSetsFeeReceiver -vvv
    function test_RevertWhen_NonOwnerSetsFeeReceiver() public {
        vm.prank(unauthorizedUser);
        vm.expectRevert();
        usdc.setFeeReceiver(makeAddr("newFeeReceiver"));
    }

    /*//////////////////////////////////////////////////////////////
                        SETTER FUNCTIONS - USDC
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_SetNuviaVault_USDC -vvv
    function test_SetNuviaVault_USDC() public {
        address newVault = makeAddr("newVault");
        usdc.setNuviaVault(newVault);
        assertEq(usdc.nuviaVault(), newVault);
    }

    // forge test --match-test test_SetProtocol_USDC -vvv
    function test_SetProtocol_USDC() public {
        address newProtocol = makeAddr("newProtocol");
        usdc.setProtocol(newProtocol);
        assertEq(usdc.protocol(), newProtocol);
    }

    // forge test --match-test test_SetFeeReceiver_USDC -vvv
    function test_SetFeeReceiver_USDC() public {
        address newFeeReceiver = makeAddr("newFeeReceiver");
        usdc.setFeeReceiver(newFeeReceiver);
        assertEq(usdc.feeReceiver(), newFeeReceiver);
    }

    /*//////////////////////////////////////////////////////////////
                        SETTER FUNCTIONS - cbBTC
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_SetNuviaVault_cbBTC -vvv
    function test_SetNuviaVault_cbBTC() public {
        address newVault = makeAddr("newVault");
        cbBtc.setNuviaVault(newVault);
        assertEq(cbBtc.nuviaVault(), newVault);
    }

    // forge test --match-test test_SetCoreContract_cbBTC -vvv
    function test_SetCoreContract_cbBTC() public {
        address newCore = makeAddr("newCore");
        cbBtc.setCoreContract(newCore);
        assertEq(cbBtc.coreContract(), newCore);
    }

    // forge test --match-test test_SetFeeTreasury_cbBTC -vvv
    function test_SetFeeTreasury_cbBTC() public {
        address newTreasury = makeAddr("newTreasury");
        cbBtc.setFeeTreasury(newTreasury);
        assertEq(cbBtc.feeTreasury(), newTreasury);
    }

    /*//////////////////////////////////////////////////////////////
                        SETTER FUNCTIONS - cbETH
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_SetNuviaVault_cbETH -vvv
    function test_SetNuviaVault_cbETH() public {
        address newVault = makeAddr("newVault");
        cbEth.setNuviaVault(newVault);
        assertEq(cbEth.nuviaVault(), newVault);
    }

    // forge test --match-test test_SetMainContract_cbETH -vvv
    function test_SetMainContract_cbETH() public {
        address newMain = makeAddr("newMain");
        cbEth.setMainContract(newMain);
        assertEq(cbEth.mainContract(), newMain);
    }

    // forge test --match-test test_SetFeeManager_cbETH -vvv
    function test_SetFeeManager_cbETH() public {
        address newManager = makeAddr("newManager");
        cbEth.setFeeManager(newManager);
        assertEq(cbEth.feeManager(), newManager);
    }

    /*//////////////////////////////////////////////////////////////
                        MINT FUNCTIONS - VAULT ONLY
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Mint_ByNuviaVault_USDC -vvv
    function test_Mint_ByNuviaVault_USDC() public {
        uint256 amount = 1000 * 10**6; // 1000 USDC

        vm.prank(nuviaVault);
        vm.expectEmit(true, true, false, true);
        emit Transfer(address(0), user1, amount);
        usdc.mint(user1, amount);

        assertEq(usdc.balanceOf(user1), amount);
        assertEq(usdc.totalSupply(), amount);
    }

    // forge test --match-test test_RevertWhen_UnauthorizedMint_USDC -vvv
    function test_RevertWhen_UnauthorizedMint_USDC() public {
        uint256 amount = 1000 * 10**6;

        vm.prank(unauthorizedUser);
        vm.expectRevert(MockUSDC.NotNuviaVault.selector);
        usdc.mint(user1, amount);
    }

    // forge test --match-test test_Mint_ByNuviaVault_cbBTC -vvv
    function test_Mint_ByNuviaVault_cbBTC() public {
        uint256 amount = 1 * 10**8; // 1 BTC

        vm.prank(nuviaVault);
        vm.expectEmit(true, true, false, true);
        emit Transfer(address(0), user1, amount);
        cbBtc.mint(user1, amount);

        assertEq(cbBtc.balanceOf(user1), amount);
        assertEq(cbBtc.totalSupply(), amount);
    }

    // forge test --match-test test_Mint_ByNuviaVault_cbETH -vvv
    function test_Mint_ByNuviaVault_cbETH() public {
        uint256 amount = 10 * 10**18; // 10 ETH

        vm.prank(nuviaVault);
        vm.expectEmit(true, true, false, true);
        emit Transfer(address(0), user1, amount);
        cbEth.mint(user1, amount);

        assertEq(cbEth.balanceOf(user1), amount);
        assertEq(cbEth.totalSupply(), amount);
    }

    /*//////////////////////////////////////////////////////////////
                        BURN FUNCTIONS - VAULT ONLY
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Burn_ByNuviaVault_USDC -vvv
    function test_Burn_ByNuviaVault_USDC() public {
        uint256 amount = 1000 * 10**6;

        // First mint
        vm.prank(nuviaVault);
        usdc.mint(user1, amount);

        // Then burn
        vm.prank(nuviaVault);
        vm.expectEmit(true, true, false, true);
        emit Transfer(user1, address(0), amount);
        usdc.burn(user1, amount);

        assertEq(usdc.balanceOf(user1), 0);
        assertEq(usdc.totalSupply(), 0);
    }

    // forge test --match-test test_RevertWhen_UnauthorizedBurn_USDC -vvv
    function test_RevertWhen_UnauthorizedBurn_USDC() public {
        uint256 amount = 1000 * 10**6;

        vm.prank(nuviaVault);
        usdc.mint(user1, amount);

        vm.prank(unauthorizedUser);
        vm.expectRevert(MockUSDC.NotNuviaVault.selector);
        usdc.burn(user1, amount);
    }

    // forge test --match-test test_RevertWhen_BurnExceedsBalance -vvv
    function test_RevertWhen_BurnExceedsBalance() public {
        uint256 mintAmount = 1000 * 10**6;
        uint256 burnAmount = 2000 * 10**6;

        vm.prank(nuviaVault);
        usdc.mint(user1, mintAmount);

        vm.prank(nuviaVault);
        vm.expectRevert();
        usdc.burn(user1, burnAmount);
    }

    /*//////////////////////////////////////////////////////////////
                        CLAIM FUNCTIONS - OWNER ONLY
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Claim_ByOwner_USDC -vvv
    function test_Claim_ByOwner_USDC() public {
        uint256 amount = 10000 * 10**6;

        vm.expectEmit(true, true, false, true);
        emit Transfer(address(0), user1, amount);
        usdc.claim(user1, amount);

        assertEq(usdc.balanceOf(user1), amount);
        assertEq(usdc.totalSupply(), amount);
    }

    // forge test --match-test test_RevertWhen_NonOwnerClaims -vvv
    function test_RevertWhen_NonOwnerClaims() public {
        uint256 amount = 10000 * 10**6;

        vm.prank(unauthorizedUser);
        vm.expectRevert();
        usdc.claim(user1, amount);
    }

    // forge test --match-test test_Claim_MultipleTokens -vvv
    function test_Claim_MultipleTokens() public {
        uint256 usdcAmount = 5000 * 10**6;
        uint256 btcAmount = 2 * 10**8;
        uint256 ethAmount = 5 * 10**18;

        usdc.claim(user1, usdcAmount);
        cbBtc.claim(user1, btcAmount);
        cbEth.claim(user1, ethAmount);

        assertEq(usdc.balanceOf(user1), usdcAmount);
        assertEq(cbBtc.balanceOf(user1), btcAmount);
        assertEq(cbEth.balanceOf(user1), ethAmount);
    }

    /*//////////////////////////////////////////////////////////////
                        TRANSFER RESTRICTIONS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Transfer_BetweenAuthorizedAddresses_ProtocolToVault -vvv
    function test_Transfer_BetweenAuthorizedAddresses_ProtocolToVault() public {
        uint256 amount = 1000 * 10**6;

        // Mint to protocol
        vm.prank(nuviaVault);
        usdc.mint(protocol, amount);

        // Transfer from protocol to vault (both authorized)
        vm.prank(protocol);
        IERC20(address(usdc)).safeTransfer(nuviaVault, amount);

        assertEq(usdc.balanceOf(nuviaVault), amount);
        assertEq(usdc.balanceOf(protocol), 0);
    }

    // forge test --match-test test_Transfer_BetweenAuthorizedAddresses_VaultToFeeReceiver -vvv
    function test_Transfer_BetweenAuthorizedAddresses_VaultToFeeReceiver() public {
        uint256 amount = 500 * 10**6;

        vm.prank(nuviaVault);
        usdc.mint(nuviaVault, amount);

        vm.prank(nuviaVault);
        IERC20(address(usdc)).safeTransfer(feeReceiver, amount);

        assertEq(usdc.balanceOf(feeReceiver), amount);
    }

    // forge test --match-test test_RevertWhen_UnauthorizedTransfer_UserToUser -vvv
    function test_RevertWhen_UnauthorizedTransfer_UserToUser() public {
        uint256 amount = 1000 * 10**6;

        // Mint to user1
        vm.prank(nuviaVault);
        usdc.mint(user1, amount);

        // Try to transfer from user1 to user2 (both unauthorized)
        vm.prank(user1);
        vm.expectRevert(MockUSDC.TransferNotAuthorized.selector);
        assertFalse(usdc.transfer(user2, amount));
    }

    // forge test --match-test test_RevertWhen_UnauthorizedTransfer_AuthorizedToUnauthorized -vvv
    function test_RevertWhen_UnauthorizedTransfer_AuthorizedToUnauthorized() public {
        uint256 amount = 1000 * 10**6;

        vm.prank(nuviaVault);
        usdc.mint(protocol, amount);

        // Try to transfer from authorized (protocol) to unauthorized (user1)
        vm.prank(protocol);
        vm.expectRevert(MockUSDC.TransferNotAuthorized.selector);
        assertFalse(usdc.transfer(user1, amount));
    }

    // forge test --match-test test_RevertWhen_UnauthorizedTransfer_UnauthorizedToAuthorized -vvv
    function test_RevertWhen_UnauthorizedTransfer_UnauthorizedToAuthorized() public {
        uint256 amount = 1000 * 10**6;

        vm.prank(nuviaVault);
        usdc.mint(user1, amount);

        // Try to transfer from unauthorized (user1) to authorized (protocol)
        vm.prank(user1);
        vm.expectRevert(MockUSDC.TransferNotAuthorized.selector);
        assertFalse(usdc.transfer(protocol, amount));
    }

    // forge test --match-test test_TransferFrom_WithApproval -vvv
    function test_TransferFrom_WithApproval() public {
        uint256 amount = 1000 * 10**6;

        vm.prank(nuviaVault);
        usdc.mint(protocol, amount);

        // Protocol approves nuviaVault
        vm.prank(protocol);
        usdc.approve(nuviaVault, amount);

        // NuviaVault transfers from protocol to feeReceiver
        vm.prank(nuviaVault);
        IERC20(address(usdc)).safeTransferFrom(protocol, feeReceiver, amount);

        assertEq(usdc.balanceOf(feeReceiver), amount);
    }

    /*//////////////////////////////////////////////////////////////
                        TRANSFER RESTRICTIONS - cbBTC
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Transfer_cbBTC_AuthorizedAddresses -vvv
    function test_Transfer_cbBTC_AuthorizedAddresses() public {
        uint256 amount = 5 * 10**8; // 5 BTC

        vm.prank(nuviaVault);
        cbBtc.mint(protocol, amount);

        vm.prank(protocol);
        IERC20(address(cbBtc)).safeTransfer(feeReceiver, amount);

        assertEq(cbBtc.balanceOf(feeReceiver), amount);
    }

    // forge test --match-test test_RevertWhen_UnauthorizedTransfer_cbBTC -vvv
    function test_RevertWhen_UnauthorizedTransfer_cbBTC() public {
        uint256 amount = 1 * 10**8;

        vm.prank(nuviaVault);
        cbBtc.mint(user1, amount);

        vm.prank(user1);
        vm.expectRevert(MockcbBTC.TransferNotAuthorized.selector);
        assertFalse(cbBtc.transfer(user2, amount));
    }

    /*//////////////////////////////////////////////////////////////
                        TRANSFER RESTRICTIONS - cbETH
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Transfer_cbETH_AuthorizedAddresses -vvv
    function test_Transfer_cbETH_AuthorizedAddresses() public {
        uint256 amount = 10 * 10**18; // 10 ETH

        vm.prank(nuviaVault);
        cbEth.mint(protocol, amount);

        vm.prank(protocol);
        IERC20(address(cbEth)).safeTransfer(feeReceiver, amount);

        assertEq(cbEth.balanceOf(feeReceiver), amount);
    }

    // forge test --match-test test_RevertWhen_UnauthorizedTransfer_cbETH -vvv
    function test_RevertWhen_UnauthorizedTransfer_cbETH() public {
        uint256 amount = 1 * 10**18;

        vm.prank(nuviaVault);
        cbEth.mint(user1, amount);

        vm.prank(user1);
        vm.expectRevert(MockcbETH.TransferNotAuthorized.selector);
        assertFalse(cbEth.transfer(user2, amount));
    }

    /*//////////////////////////////////////////////////////////////
                            EDGE CASES
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_MintZeroAmount -vvv
    function test_MintZeroAmount() public {
        vm.prank(nuviaVault);
        usdc.mint(user1, 0);

        assertEq(usdc.balanceOf(user1), 0);
        assertEq(usdc.totalSupply(), 0);
    }

    // forge test --match-test test_BurnZeroAmount -vvv
    function test_BurnZeroAmount() public {
        uint256 amount = 1000 * 10**6;

        vm.prank(nuviaVault);
        usdc.mint(user1, amount);

        vm.prank(nuviaVault);
        usdc.burn(user1, 0);

        assertEq(usdc.balanceOf(user1), amount);
    }

    // forge test --match-test test_TransferZeroAmount_AuthorizedAddresses -vvv
    function test_TransferZeroAmount_AuthorizedAddresses() public {
        vm.prank(protocol);
        IERC20(address(usdc)).safeTransfer(nuviaVault, 0);

        assertEq(usdc.balanceOf(nuviaVault), 0);
    }

    // forge test --match-test test_ApproveAndAllowance -vvv
    function test_ApproveAndAllowance() public {
        uint256 amount = 1000 * 10**6;

        vm.prank(protocol);
        vm.expectEmit(true, true, false, true);
        emit Approval(protocol, nuviaVault, amount);
        usdc.approve(nuviaVault, amount);

        assertEq(usdc.allowance(protocol, nuviaVault), amount);
    }

    // forge test --match-test test_MultipleMintsAccumulate -vvv
    function test_MultipleMintsAccumulate() public {
        uint256 amount1 = 1000 * 10**6;
        uint256 amount2 = 500 * 10**6;

        vm.startPrank(nuviaVault);
        usdc.mint(user1, amount1);
        usdc.mint(user1, amount2);
        vm.stopPrank();

        assertEq(usdc.balanceOf(user1), amount1 + amount2);
        assertEq(usdc.totalSupply(), amount1 + amount2);
    }

    // forge test --match-test test_MintBurnCycle -vvv
    function test_MintBurnCycle() public {
        uint256 amount = 1000 * 10**6;

        vm.startPrank(nuviaVault);

        // Mint
        usdc.mint(user1, amount);
        assertEq(usdc.balanceOf(user1), amount);

        // Burn half
        usdc.burn(user1, amount / 2);
        assertEq(usdc.balanceOf(user1), amount / 2);

        // Mint again
        usdc.mint(user1, amount / 2);
        assertEq(usdc.balanceOf(user1), amount);

        // Burn all
        usdc.burn(user1, amount);
        assertEq(usdc.balanceOf(user1), 0);

        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                        FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test testFuzz_Mint -vvv
    function testFuzz_Mint(uint256 amount) public {
        vm.assume(amount > 0 && amount < type(uint128).max);

        vm.prank(nuviaVault);
        usdc.mint(user1, amount);

        assertEq(usdc.balanceOf(user1), amount);
        assertEq(usdc.totalSupply(), amount);
    }

    // forge test --match-test testFuzz_Burn -vvv
    function testFuzz_Burn(uint256 amount) public {
        vm.assume(amount > 0 && amount < type(uint128).max);

        vm.startPrank(nuviaVault);
        usdc.mint(user1, amount);
        usdc.burn(user1, amount);
        vm.stopPrank();

        assertEq(usdc.balanceOf(user1), 0);
        assertEq(usdc.totalSupply(), 0);
    }

    // forge test --match-test testFuzz_Transfer_AuthorizedAddresses -vvv
    function testFuzz_Transfer_AuthorizedAddresses(uint256 amount) public {
        vm.assume(amount > 0 && amount < type(uint128).max);

        vm.prank(nuviaVault);
        usdc.mint(protocol, amount);

        vm.prank(protocol);
        IERC20(address(usdc)).safeTransfer(feeReceiver, amount);

        assertEq(usdc.balanceOf(feeReceiver), amount);
        assertEq(usdc.balanceOf(protocol), 0);
    }

    /*//////////////////////////////////////////////////////////////
                        INVARIANT TESTS
    //////////////////////////////////////////////////////////////*/

    // NOTE: Invariant test disabled - requires handler contract for proper fuzzing
    // forge test --match-test invariant_TotalSupplyEqualsSumOfBalances -vvv
    // function invariant_TotalSupplyEqualsSumOfBalances() public view {
    //     uint256 totalBalances = usdc.balanceOf(nuviaVault)
    //         + usdc.balanceOf(protocol)
    //         + usdc.balanceOf(feeReceiver)
    //         + usdc.balanceOf(user1)
    //         + usdc.balanceOf(user2);

    //     assertEq(usdc.totalSupply(), totalBalances);
    // }

    // forge test --match-test test_Invariant_NoUnauthorizedMinting -vvv
    function test_Invariant_NoUnauthorizedMinting() public {
        uint256 initialSupply = usdc.totalSupply();

        // Try various unauthorized minting attempts
        vm.prank(user1);
        vm.expectRevert(MockUSDC.NotNuviaVault.selector);
        usdc.mint(user1, 1000);

        assertEq(usdc.totalSupply(), initialSupply);
    }

    /*//////////////////////////////////////////////////////////////
                        INTEGRATION TESTS
    //////////////////////////////////////////////////////////////*/

    // forge test --match-test test_Integration_CompleteFlow -vvv
    function test_Integration_CompleteFlow() public {
        uint256 mintAmount = 10000 * 10**6;
        uint256 transferAmount = 1000 * 10**6;
        uint256 burnAmount = 500 * 10**6;

        // 1. Owner claims initial supply
        usdc.claim(protocol, mintAmount);
        assertEq(usdc.balanceOf(protocol), mintAmount);

        // 2. Protocol transfers to vault
        vm.prank(protocol);
        IERC20(address(usdc)).safeTransfer(nuviaVault, transferAmount);
        assertEq(usdc.balanceOf(nuviaVault), transferAmount);

        // 3. Vault mints more tokens
        vm.prank(nuviaVault);
        usdc.mint(feeReceiver, mintAmount);
        assertEq(usdc.balanceOf(feeReceiver), mintAmount);

        // 4. Fee receiver transfers to protocol
        vm.prank(feeReceiver);
        IERC20(address(usdc)).safeTransfer(protocol, transferAmount);

        // 5. Vault burns some tokens
        vm.prank(nuviaVault);
        usdc.burn(feeReceiver, burnAmount);

        // Verify final state
        uint256 expectedTotal = mintAmount * 2 - burnAmount;
        assertEq(usdc.totalSupply(), expectedTotal);
    }

    // forge test --match-test test_Integration_MultiTokenFlow -vvv
    function test_Integration_MultiTokenFlow() public {
        uint256 amount = 1000;

        // Mint all tokens
        vm.startPrank(nuviaVault);
        usdc.mint(protocol, amount * 10**6);
        cbBtc.mint(protocol, amount * 10**8);
        cbEth.mint(protocol, amount * 10**18);
        vm.stopPrank();

        // Transfer all tokens to fee receiver
        vm.startPrank(protocol);
        IERC20(address(usdc)).safeTransfer(feeReceiver, amount * 10**6);
        IERC20(address(cbBtc)).safeTransfer(feeReceiver, amount * 10**8);
        IERC20(address(cbEth)).safeTransfer(feeReceiver, amount * 10**18);
        vm.stopPrank();

        // Verify balances
        assertEq(usdc.balanceOf(feeReceiver), amount * 10**6);
        assertEq(cbBtc.balanceOf(feeReceiver), amount * 10**8);
        assertEq(cbEth.balanceOf(feeReceiver), amount * 10**18);
    }
}
