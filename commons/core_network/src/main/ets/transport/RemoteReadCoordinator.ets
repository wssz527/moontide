import { ServerMeta } from '../models/AuthAndDeviceModels';
import { AgentRuntimeState, AgentTurnsPage, SessionPromptsSnapshot } from '../models/ConversationModels';
import { InteractionState } from '../models/InteractionAndTaskModels';
import { SessionListResponse, SessionSummary } from '../models/WorkspaceAndSessionModels';

export type RemoteReadResult = ServerMeta | AgentRuntimeState | AgentTurnsPage | SessionPromptsSnapshot |
  InteractionState[] | SessionListResponse | SessionSummary;

export class RemoteReadCoordinator {
  private readonly flights: Map<string, Promise<RemoteReadResult>> = new Map<string, Promise<RemoteReadResult>>();

  run<T extends RemoteReadResult>(key: string, read: () => Promise<T>): Promise<T> {
    const existing: Promise<RemoteReadResult> | undefined = this.flights.get(key);
    if (existing !== undefined) {
      return existing as Promise<T>;
    }
    const flight: Promise<T> = read().finally((): void => {
      if (this.flights.get(key) === flight) {
        this.flights.delete(key);
      }
    });
    this.flights.set(key, flight);
    return flight;
  }

  forget(key: string): void {
    this.flights.delete(key);
  }

  clear(): void {
    this.flights.clear();
  }
}
