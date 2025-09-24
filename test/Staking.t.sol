// SPDX-License-Identifier: SEE LICENSE IN LICENSE
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import {StakingRewards, IERC20} from "src/Staking.sol";
import {MockERC20} from "src/MockErc20.sol";

contract StakingTest is Test {
    StakingRewards staking;
    MockERC20 stakingToken;
    MockERC20 rewardToken;

    address owner = makeAddr("owner");
    address bob = makeAddr("bob");
    address dso = makeAddr("dso");

    function setUp() public {
        vm.startPrank(owner);
        stakingToken = new MockERC20();
        rewardToken = new MockERC20();
        staking = new StakingRewards(
            address(stakingToken),
            address(rewardToken)
        );
        vm.stopPrank();
    }

    function test_alwaysPass() public view {
        assertEq(staking.owner(), owner, "Wrong owner set");
        assertEq(
            address(staking.stakingToken()),
            address(stakingToken),
            "Wrong staking token address"
        );
        assertEq(
            address(staking.rewardsToken()),
            address(rewardToken),
            "Wrong reward token address"
        );

        assertTrue(true);
    }

    function test_cannot_stake_amount0() public {
        deal(address(stakingToken), bob, 10e18);
        // start prank to assume user is making subsequent calls
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(
            address(staking),
            type(uint256).max
        );

        // we are expecting a revert if we deposit/stake zero
        vm.expectRevert("amount = 0");
        staking.stake(0);
        vm.stopPrank();
    }

    function test_can_stake_successfully() public {
        deal(address(stakingToken), bob, 10e18);
        // start prank to assume user is making subsequent calls
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(
            address(staking),
            type(uint256).max
        );
        uint256 _totalSupplyBeforeStaking = staking.totalSupply();
        staking.stake(5e18);
        assertEq(staking.balanceOf(bob), 5e18, "Amounts do not match");
        assertEq(
            staking.totalSupply(),
            _totalSupplyBeforeStaking + 5e18,
            "totalsupply didnt update correctly"
        );
    }

    function test_cannot_withdraw_amount0() public {
        vm.prank(bob);
        vm.expectRevert("amount = 0");
        staking.withdraw(0);
    }

    function test_can_withdraw_deposited_amount() public {
        test_can_stake_successfully();

        uint256 userStakebefore = staking.balanceOf(bob);
        uint256 totalSupplyBefore = staking.totalSupply();
        staking.withdraw(2e18);
        assertEq(
            staking.balanceOf(bob),
            userStakebefore - 2e18,
            "Balance didnt update correctly"
        );
        assertLt(
            staking.totalSupply(),
            totalSupplyBefore,
            "total supply didnt update correctly"
        );
    }

    function test_notify_Rewards() public {
        // check that it reverts if non owner tried to set duration
        vm.expectRevert("not authorized");
        staking.setRewardsDuration(1 weeks);

        // simulate owner calls setReward successfully
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        assertEq(staking.duration(), 1 weeks, "duration not updated correctly");
        // log block.timestamp
        console.log("current time", block.timestamp);
        // move time foward
        vm.warp(block.timestamp + 200);
        // notify rewards
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);

        // trigger revert
        vm.expectRevert("reward rate = 0");
        staking.notifyRewardAmount(1);

        // trigger second revert
        vm.expectRevert("reward amount > balance");
        staking.notifyRewardAmount(200 ether);

        // trigger first type of flow success
        staking.notifyRewardAmount(100 ether);
        assertEq(staking.rewardRate(), uint256(100 ether) / uint256(1 weeks));
        assertEq(
            staking.finishAt(),
            uint256(block.timestamp) + uint256(1 weeks)
        );
        assertEq(staking.updatedAt(), block.timestamp);

        // trigger setRewards distribution revert
        vm.expectRevert("reward duration not finished");
        staking.setRewardsDuration(1 weeks);
    }

    function test_lastTimeRewardApplicable() public {
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);

        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Test when block.timestamp < finishAt
        assertEq(staking.lastTimeRewardApplicable(), block.timestamp);

        // Test when block.timestamp >= finishAt
        vm.warp(block.timestamp + 2 weeks);
        assertEq(staking.lastTimeRewardApplicable(), staking.finishAt());
    }

    function test_rewardPerToken_with_supply() public {
        test_can_stake_successfully(); // Stakes 5e18

        vm.startPrank(owner);
        staking.setRewardsDuration(1 weeks);

        deal(address(rewardToken), owner, 100 ether);

        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        vm.warp(block.timestamp + 1 days);
        assertGt(staking.rewardPerToken(), 0);
    }

    function test_earned_function() public {
        test_can_stake_successfully();

        vm.startPrank(owner);
        staking.setRewardsDuration(1 weeks);

        deal(address(rewardToken), owner, 100 ether);
        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Initially earned should be 0
        assertEq(staking.earned(bob), 0);

        // After time passes, should have earned rewards
        vm.warp(block.timestamp + 1 days);
        assertGt(staking.earned(bob), 0);
    }


    function test_getReward_no_rewards() public {
        vm.prank(bob);
        uint256 balanceBefore = rewardToken.balanceOf(bob);
        staking.getReward();
        assertEq(rewardToken.balanceOf(bob), balanceBefore);
    }

    function test_notifyRewardAmount_before_finish() public {
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);

        deal(address(rewardToken), owner, 200 ether);
        vm.startPrank(owner);
        rewardToken.transfer(address(staking), 200 ether);

        // First notification
        staking.notifyRewardAmount(100 ether);
        uint256 firstFinishAt = staking.finishAt();

        // Second notification before first finishes
        vm.warp(block.timestamp + 1 days);
        staking.notifyRewardAmount(50 ether);

        // Should extend finish time
        assertGt(staking.finishAt(), firstFinishAt);
        vm.stopPrank();
    }

    function test_multiple_users_staking() public {
        // Setup rewards first
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);

        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Bob stakes
        deal(address(stakingToken), bob, 10e18);
        vm.startPrank(bob);
        stakingToken.approve(address(staking), type(uint256).max);
        staking.stake(5e18);
        vm.stopPrank();

        // DSO stakes (tests updateReward with different account)
        deal(address(stakingToken), dso, 10e18);
        vm.startPrank(dso);
        stakingToken.approve(address(staking), type(uint256).max);
        staking.stake(3e18);
        vm.stopPrank();

        assertEq(staking.balanceOf(bob), 5e18);
        assertEq(staking.balanceOf(dso), 3e18);
        assertEq(staking.totalSupply(), 8e18);
    }

    function test_min_function_coverage() public {
        // This is tested implicitly in lastTimeRewardApplicable
        // but we can verify both branches work
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);

        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Test x <= y case (block.timestamp <= finishAt)
        uint256 result1 = staking.lastTimeRewardApplicable();
        assertEq(result1, block.timestamp);

        // Test x > y case (block.timestamp > finishAt)
        vm.warp(block.timestamp + 2 weeks);
        uint256 result2 = staking.lastTimeRewardApplicable();
        assertEq(result2, staking.finishAt());
    }

function test_stake_insufficient_balance() public {
    vm.startPrank(bob);
    stakingToken.approve(address(staking), type(uint256).max);
    // Expect any revert (MockERC20 custom error selector not available here)
    vm.expectRevert();
    staking.stake(1e18);
    vm.stopPrank();
}
function test_stake_insufficient_allowance() public {
    deal(address(stakingToken), bob, 1e18);
    vm.startPrank(bob);
    stakingToken.approve(address(staking), 0.5e18);
    // Expect any revert (MockERC20 custom error selector not available here)
    vm.expectRevert();
    staking.stake(1e18);
    vm.stopPrank();
}

function test_getReward_transfers_rewards() public {
    deal(address(stakingToken), bob, 5e18);
    vm.startPrank(bob);
    stakingToken.approve(address(staking), type(uint256).max);
    staking.stake(5e18);
    vm.stopPrank();
    vm.prank(owner);
    staking.setRewardsDuration(1 weeks);
    deal(address(rewardToken), owner, 100 ether);
    vm.startPrank(owner);
    rewardToken.transfer(address(staking), 100 ether);
    staking.notifyRewardAmount(100 ether);
    vm.stopPrank();
    vm.warp(block.timestamp + 1 days);
    vm.startPrank(bob);
    uint256 balanceBefore = rewardToken.balanceOf(bob);
    staking.getReward();
    assertGt(rewardToken.balanceOf(bob), balanceBefore);
    vm.stopPrank();
}

function test_notifyRewardAmount_finishAt_passed() public {
    vm.prank(owner);
    staking.setRewardsDuration(1 weeks);
    deal(address(rewardToken), owner, 100 ether);
    vm.startPrank(owner);
    rewardToken.transfer(address(staking), 100 ether);
    staking.notifyRewardAmount(100 ether);
    vm.warp(block.timestamp + 1 weeks + 1);
    staking.notifyRewardAmount(50 ether);
    assertEq(staking.rewardRate(), uint256(50 ether) / uint256(1 weeks));
    vm.stopPrank();
}

function test_updateReward_address_zero() public {
    vm.prank(owner);
    staking.setRewardsDuration(1 weeks);
    deal(address(rewardToken), owner, 100 ether);
    vm.startPrank(owner);
    rewardToken.transfer(address(staking), 100 ether);
    staking.notifyRewardAmount(100 ether);
    assertEq(staking.rewards(address(0)), 0);
    vm.stopPrank();
}
}
