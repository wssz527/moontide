import { ChatStagePanel } from './ChatStagePanel';

@ComponentV2
export struct ChatStageStub {
  @Param compactMode: boolean = false;
  @Param topReserveVp: number = 0;
  @Param bottomReserveVp: number = 0;
  @Param externalScroller?: ListScroller = undefined;
  @Param onOpenRoute?: (routeName: string) => void = undefined;

  build() {
    ChatStagePanel({
      compactMode: this.compactMode,
      topReserveVp: this.topReserveVp,
      bottomReserveVp: this.bottomReserveVp,
      externalScroller: this.externalScroller,
      onOpenRoute: this.onOpenRoute
    })
  }
}
