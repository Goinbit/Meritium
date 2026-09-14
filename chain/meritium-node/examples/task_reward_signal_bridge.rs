use std::{env, fs};

use alloy_primitives::{hex, Address, B256};
use meritium_node::{
    decode_task_reward_signal_log, ingest_task_reward_signal_logs_for_block, AgentRewardOracle,
    SharedPendingRewardBatch, SharedPoawAgentRewardOracle, TaskRewardSignalContext,
    TaskRewardSignalLogRef,
};
use meritium_poaw_engine::PoAWEngine;
use monad_types::{Epoch, SeqNum};

fn main() -> Result<(), String> {
    let path = env::args()
        .nth(1)
        .ok_or_else(|| "usage: task_reward_signal_bridge <skill-mining-smoke.json>".to_owned())?;
    let value: serde_json::Value = serde_json::from_str(
        &fs::read_to_string(&path).map_err(|err| format!("failed to read {path}: {err}"))?,
    )
    .map_err(|err| format!("failed to parse {path}: {err}"))?;

    let log = value
        .pointer("/task/rewardSignalLog")
        .ok_or_else(|| "missing /task/rewardSignalLog".to_owned())?;
    let topics = log
        .get("topics")
        .and_then(serde_json::Value::as_array)
        .ok_or_else(|| "missing rewardSignalLog.topics".to_owned())?
        .iter()
        .map(|topic| hex_to_b256(value_as_str(topic, "topic")?))
        .collect::<Result<Vec<_>, _>>()?;
    let data = hex_to_bytes(value_as_str(
        log.get("data")
            .ok_or_else(|| "missing rewardSignalLog.data".to_owned())?,
        "data",
    )?)?;
    let source_block = SeqNum(
        log.get("blockNumber")
            .and_then(serde_json::Value::as_u64)
            .ok_or_else(|| "missing rewardSignalLog.blockNumber".to_owned())?,
    );
    let reward_block = SeqNum(source_block.0 + 2);

    let signal = decode_task_reward_signal_log(&topics, &data)
        .map_err(|err| format!("failed to decode TaskRewardSignal log: {err:?}"))?;
    let source = SharedPendingRewardBatch::default();
    let pending_count = ingest_task_reward_signal_logs_for_block(
        &source,
        reward_block,
        [TaskRewardSignalLogRef {
            topics: &topics,
            data: &data,
        }],
        TaskRewardSignalContext::default(),
    )
    .map_err(|err| format!("failed to ingest TaskRewardSignal log: {err:?}"))?;
    let oracle = SharedPoawAgentRewardOracle::new(PoAWEngine::new(), source);
    let rewards = oracle.rewards_for_block(reward_block, Epoch(0), Address::ZERO);
    let reward = rewards
        .first()
        .ok_or_else(|| "expected at least one PoAW reward".to_owned())?;

    println!(
        "{}",
        serde_json::to_string_pretty(&serde_json::json!({
            "ok": true,
            "sourceBlock": source_block.0,
            "rewardBlock": reward_block.0,
            "pendingCount": pending_count,
            "decoded": {
                "taskId": b256_hex(signal.task_id),
                "agentId": b256_hex(signal.agent_id),
                "baseReward": signal.base_reward.to_string(),
                "qualityScore": signal.quality_score,
                "createdAt": signal.created_at_secs,
                "completedAt": signal.completed_at_secs
            },
            "reward": {
                "agentId": b256_hex(reward.agent_id),
                "poawScore": reward.poaw_score,
                "rewardAmount": reward.reward_amount.to_string()
            }
        }))
        .map_err(|err| format!("failed to encode output JSON: {err}"))?
    );

    Ok(())
}

fn value_as_str<'a>(value: &'a serde_json::Value, field: &str) -> Result<&'a str, String> {
    value
        .as_str()
        .ok_or_else(|| format!("expected {field} to be a string"))
}

fn hex_to_b256(value: &str) -> Result<B256, String> {
    let bytes = hex_to_bytes(value)?;
    if bytes.len() != 32 {
        return Err(format!(
            "expected 32-byte topic, got {} bytes for {value}",
            bytes.len()
        ));
    }
    Ok(B256::from_slice(&bytes))
}

fn hex_to_bytes(value: &str) -> Result<Vec<u8>, String> {
    let raw = value
        .strip_prefix("0x")
        .or_else(|| value.strip_prefix("0X"))
        .unwrap_or(value);
    hex::decode(raw).map_err(|err| format!("invalid hex {value}: {err}"))
}

fn b256_hex(value: B256) -> String {
    format!("0x{}", hex::encode(value))
}
