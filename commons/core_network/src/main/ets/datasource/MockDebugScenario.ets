import { ConnectionHealthState } from '../models/ProtocolEnvelope';

export const MOCK_SLOW_TASK_SYNC_DELAY_MS: number = 1200;

export enum MockDebugScenario {
  NORMAL_STREAMING = 'normal_streaming',
  PENDING_APPROVAL = 'pending_approval',
  HOST_SLEEPING_504 = 'host_sleeping_504',
  PLAN_REVIEW = 'plan_review',
  HIGH_RISK_BLOCK = 'high_risk_block',
  QUESTION_PROMPT = 'question_prompt',
  SLOW_TASK_SYNC = 'slow_task_sync'
}

export interface MockScenarioDescriptor {
  scenario: MockDebugScenario;
  label: string;
  summary: string;
  targetHealth: ConnectionHealthState;
}

export interface IMockScenarioController {
  getCurrentScenario(): MockDebugScenario;
  listAvailableScenarios(): MockScenarioDescriptor[];
  applyScenario(scenario: MockDebugScenario): Promise<void>;
  resetDemoState(): Promise<void>;
}
