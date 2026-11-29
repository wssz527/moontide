import {
  AppFontScaleKey,
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { RcDevice, SshHostItem, WorkspaceFocusStore } from '@kimi/core_network';
import {
  describeDeviceTone,
  describePlatform,
  describeSshStatus,
  DeviceTone,
  isSshStatusHealthy,
  resolveDeviceTone
} from '../models/DevicesSidebarModels';
import { DevicesBadge, DevicesStatusDot } from './DevicesUiAtoms';

// 行内忙态集中到一个 @ObservedV2 对象：设备大厅用稳定键复用行节点，
// 只有把「探活中/切换中/连接中」做成 @Trace，节点不重建也能显示新的按钮状态。
@ObservedV2
export class HallBusyState {
  @Trace busy: boolean = false;
  @Trace wakeningDeviceId: string = '';
  @Trace switchingDeviceId: string = '';
  @Trace connectingHostId: string = '';
  @Trace switchingHostId: string = '';
}

@ComponentV2
export struct HallDeviceRow {
  @Require @Param device: RcDevice;
  @Require @Param focus: WorkspaceFocusStore;
  @Require @Param state: HallBusyState;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param menuItems: MenuElement[] = [];
  @Param onWake?: () => void = undefined;
  @Param onSwitch?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private isActive(): boolean {
    return this.focus.activeDeviceId === this.device.deviceId && this.focus.activeHostId.length === 0;
  }

  private toneColor(): string {
    const tone: DeviceTone = resolveDeviceTone(this.device);
    if (tone === 'online') {
      return this.palette().successGreen;
    }
    if (tone === 'sleeping') {
      return this.palette().warningAmber;
    }
    if (tone === 'deactivated') {
      return this.palette().textTertiary;
    }
    return this.palette().dangerRed;
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: KimiSpacing.XS }) {
        DevicesStatusDot({
          color: this.toneColor(),
          diameter: 7,
          halo: resolveDeviceTone(this.device) === 'online'
        })

        Column({ space: 2 }) {
          Row({ space: 5 }) {
            Text(this.device.alias.length > 0 ? this.device.alias : this.device.deviceId)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
              .lineHeight(scaleLineHeight(18, this.fontScale))
              .fontWeight(this.isActive() ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.palette().textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (this.isActive()) {
              DevicesBadge({
                label: '当前',
                textColor: this.palette().textPrimary,
                fillColor: this.palette().surfaceSubtle,
                micro: true,
                fontScale: this.fontScale
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(`${describePlatform(this.device.platform)} · ${describeDeviceTone(resolveDeviceTone(this.device))}`)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleLineHeight(15, this.fontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      if (resolveDeviceTone(this.device) === 'sleeping') {
        Text('HTTP 504：目标电脑休眠或合盖，点击「探活」唤醒并重新建立通道。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(16, this.fontScale))
          .fontColor(this.palette().warningAmber)
          .maxLines(2)
          .width('100%')
      }

      Row({ space: KimiSpacing.XXS }) {
        Button(this.wakeLabel())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .constraintSize({ minHeight: 32 })
          .padding({ left: 11, right: 11, top: 4, bottom: 4 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .opacity(this.state.wakeningDeviceId.length > 0 ? 0.45 : 1)
          .onClick(() => {
            if (this.state.wakeningDeviceId.length > 0) {
              return;
            }
            if (this.onWake !== undefined) {
              this.onWake();
            }
          })

        Button(this.switchLabel())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .fontColor(this.isActive() ? this.palette().textTertiary : this.palette().textPrimary)
          .constraintSize({ minHeight: 32 })
          .padding({ left: 11, right: 11, top: 4, bottom: 4 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .opacity(this.state.busy ? 0.45 : 1)
          .onClick(() => {
            if (this.isActive() || this.state.busy) {
              return;
            }
            if (this.onSwitch !== undefined) {
              this.onSwitch();
            }
          })

        Blank()

        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.more'))
            .fontSize(16)
            .fontColor([this.palette().textTertiary])
        }
        .width(36)
        .height(36)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderRadius(KimiRadiusScale.SMALL)
        .accessibilityText('设备操作')
        .bindMenu(this.menuItems)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadiusScale.MEDIUM)
    .backgroundColor(this.isActive() ? this.palette().surfaceSubtle : this.palette().surfaceCard)
  }

  private wakeLabel(): string {
    return this.state.wakeningDeviceId === this.device.deviceId ? '探活中…' : '探活';
  }

  private switchLabel(): string {
    if (this.isActive()) {
      return '使用中';
    }
    return this.state.switchingDeviceId === this.device.deviceId ? '切换中…' : '切换';
  }
}

@ComponentV2
export struct HallSshRow {
  @Require @Param host: SshHostItem;
  @Require @Param focus: WorkspaceFocusStore;
  @Require @Param state: HallBusyState;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTap?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private actionLabel(): string {
    if (this.state.connectingHostId === this.host.id) {
      return '连接中…';
    }
    if (this.state.switchingHostId === this.host.id) {
      return '连接中…';
    }
    if (this.focus.activeHostId === this.host.id) {
      return '切回本机';
    }
    return isSshStatusHealthy(this.host.status) ? '选择' : '连接';
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      DevicesStatusDot({
        color: isSshStatusHealthy(this.host.status) ? this.palette().successGreen : this.palette().warningAmber,
        diameter: 6
      })
      Column({ space: 2 }) {
        Text(this.host.name.length > 0 ? this.host.name : this.host.host)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
          .lineHeight(scaleLineHeight(18, this.fontScale))
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(`${this.host.host} · ${describeSshStatus(this.host.status)}`)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(15, this.fontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button(this.actionLabel())
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .fontColor(this.palette().textPrimary)
        .constraintSize({ minHeight: 32 })
        .padding({ left: 11, right: 11, top: 4, bottom: 4 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        .opacity(this.state.busy || this.state.connectingHostId.length > 0 ? 0.45 : 1)
        .flexShrink(0)
        .onClick(() => {
          if (this.state.busy || this.state.connectingHostId.length > 0) {
            return;
          }
          if (this.onTap !== undefined) {
            this.onTap();
          }
        })
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
    .borderRadius(KimiRadiusScale.SMALL)
    .alignItems(VerticalAlign.Center)
  }
}
