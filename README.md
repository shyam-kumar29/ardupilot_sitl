# PART Ardupilot Aircraft Simulator

## Goals:

Make an easy-to-use simulation solution for testing out Ardupilot configurations in a simulated environment.

This is accomplished via:
 - One container for ardupilot SITL (+ mavproxy).
 - One container for Gazebo server (no client).
 - Network these two containers together.
 - Provide a convinient option for users running gazebo client on their host OS to connect both a Gazebo client and an addition GCS to these containers.

> __TODO:__
> Also includes utils to generate new plane models for use in Gazebo.

Far future:
 - SITL Jetson code that can connect to fake Gazebo camera and ardupilot SITL.
 - SITL GNC code.

## List of Containers:
 - `ardupilot/ardupilot-dev-base` [**EXTERNAL**] From the official ardupilot repo. Contains nescessary reqs to comile ardupilot, but not the ardupilot repo itself.
 - `ardupilot-sitl` [**EXTERNAL**] Depends on ardupilot-dev-base. Runs the actual sitl + an interactive but no gui mavproxy that u can interact with.
    - This needs to be modified, because right now it only compiles copter.
 - `gazebo-harmonic` A build of gazebo harmonic.
 - `ardupilot-gazebo` Based on gazebo-harmonic. Builds the ardupilot gazebo plugin, adds it and sample models/worlds to gazebo's environment variables.

## Setup Instructions

<details>
<summary> This project's challenges and motivating factors (also some awesome technical details): </summary>

> I don't actually know anything about networking.
> Everything here I learned solely for this project and is probably wrong.
> Half of this information was based on one 2am session with ChatGPT (available [here](https://chatgpt.com/share/69025543-a558-8005-a144-6fae470b78b0)).
> I'm normally a Chat hater.

The main challenge for this project is networking.
Networking SITL with Gazebo is pretty chill (just a TCP connection), connecting MavProxy and another GCS is also pretty chill, but connecting Gazebo client to Gazebo server is really annoying.
Gazebo client/server uses normal TCP connections to send most of its data, but (by default) it uses UDP multicast to do discovery.
This is horrible for containers, especially on MacOS/Windows (our main use case), but can be bypassed.

### MacOS Specific

For Mac, docker containers run within an actual, fully-fledged Linux VM, see chat GPT's wonderful diagram here:
```
+--------------------+
| Your Mac (192.168.4.29) 
|  +---------------------------+   <-- Barrier 1
|  | Docker VM (e.g. 192.168.65.2) 
|  |   +--------------------+      <-- Barrier 2
|  |   | Container (172.17.0.2)    
|  |   +--------------------+
|  +---------------------------+
+--------------------+
```

Normally, on Linux, running docker with `--net=host` allows containers to access the normal network as if they were just another process on the host machine.
On MacOS, however, this just allows the containers to access the VM's networking capabilites, and, using Docker Desktop, the VM is not reachable from MacOS.
So it just removes `Barrier 2` from the diagram, but `Barrier 1` still exists.

As an asside, normally, programs get through Barrier 1 via port forwarding, so their accesses to the (VM's? Mac's? Idk whatever gets to the internet) IP address simply get forwarded to localhost/127.0.0.1 on MacOS, and vice versa.
This won't work for Gazebo for a number of reasons.
First, UDP multicast can't get through it (again tho this can be bypassed). 
Second, Gazebo uses a ton of TCP ports for its various publishers. Each port to be forwarded in docker has to be specified, so this becomes infeasible.
Third, I am 90% sure the client and the server tell each other which IP address they can be reached at. This is bad, because the client needs to access the server at localhost, but the server needs to be recieving TCP packets at the VM's IP, so if the server tells the client it is recieving at the VM's IP, the client won't go to localhost, which it must do for port-forwarding to work.

To get rid of Barrier 1 I opted to switch from the Docker Desktop' runtime to [Colima](https://github.com/abiosoft/colima).
This has the advantage of making the VM's IP address reachable from MacOS.
Now, when pinging the VM from MacOS you actually get a response as opposed to before where the host was just unreachable.
Now we can tell the server to adveritise on that IP, and it will actually be reachable by the client at the same IP, and we are done!
It sounds so simple, and it kind of is, but man was this a struggle to get to.
</details>

### MacOS

#### You must install:
- Docker CLI ([brew has just the cli](https://formulae.brew.sh/formula/docker#default)  or you can install all of [Docker Desktop](https://docs.docker.com/desktop/setup/install/mac-install/))
- [Colima](https://github.com/abiosoft/colima)
    - If you want you can make it a service like brew asks. I didn't though.
- [Gazebo Harmonic](https://gazebosim.org/docs/harmonic/install_osx/)

#### Check gazebo version:
```
$ gz sim --version
Gazebo Sim, version 8.9.0
Copyright (C) 2018 Open Source Robotics Foundation.
Released under the Apache 2.0 License.
```

#### Deactivate Docker Desktop:

If the whale is up in your menu bar, click on it and hit quit.

#### Configure Colima:

Run `colima template` (optional `--editor nvim` to set your editor) to edit your default configuration.
This configuration applies to the whole colima VM.

You must set:
- `network` > `address` = `true`

And you should probably update cores/ram.
I did 4 cores & 12 GB ram, but that was for building the containers and I just have been too lazy to switch from that.

All of these setting can be overidden when you start colima. See `colima start --help`.

#### Start colima

Just run `colima start` with any flags you feel you want.

You can confirm it was successful by running:
```
$ colima status
INFO[0000] colima is running using macOS Virtualization.Framework
INFO[0000] arch: aarch64
INFO[0000] runtime: docker
INFO[0000] mountType: virtiofs
INFO[0000] address: 192.168.64.2
INFO[0000] docker socket: unix:///Users/phitch/.colima/default/docker.sock
INFO[0000] containerd socket: unix:///Users/phitch/.colima/default/containerd.sock

$ docker context show
colima
```
If just the docker context command doesn't give `colima`, it likely means you didn't stop Docker Desktop. There are a lot more useful sub-commands in `docker context` so take a look at those.

#### Build those containers!

`cd` into this repo and just run the `build.sh` script! If a build failes (likely on the gazebo-harmonic image) and it gives a message about the colima docker socket then just do `colima restart` or `colima stop` followed by `colima start` with cli args.
You may need to give the vm more ram or fewer cores so it uses less ram (and you can do this in the cli args for start).
I separated the gazebo build steps into distinct RUN commands in the dockerfile so you shouldn't lose too much progress.

#### Run Gazebo!

Ok so now we've done the easy part, time for the hard stuff (aka networking).

><details>
><summary>My setup rn (so I don't forget)</summary>
>
>#### In Docker
>```
>$ ip address show
>1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
>    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
>    inet 127.0.0.1/8 scope host lo
>       valid_lft forever preferred_lft forever
>    inet6 ::1/128 scope host noprefixroute
>       valid_lft forever preferred_lft forever
>2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP group default qlen 1000
>    link/ether 52:55:55:ad:05:39 brd ff:ff:ff:ff:ff:ff
>    inet 192.168.5.1/24 metric 200 brd 192.168.5.255 scope global dynamic eth0
>       valid_lft 3294sec preferred_lft 3294sec
>    inet6 fe80::5055:55ff:fead:539/64 scope link
>       valid_lft forever preferred_lft forever
>3: col0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP group default qlen 1000
>    link/ether 52:55:55:b1:5b:46 brd ff:ff:ff:ff:ff:ff
>    inet 192.168.64.2/24 metric 100 brd 192.168.64.255 scope global dynamic col0
>       valid_lft 3299sec preferred_lft 3299sec
>    inet6 fdc0:b9af:df66:761f:5055:55ff:feb1:5b46/64 scope global dynamic mngtmpaddr noprefixroute
>       valid_lft 2591979sec preferred_lft 604779sec
>    inet6 fe80::5055:55ff:feb1:5b46/64 scope link
>       valid_lft forever preferred_lft forever
>4: docker0: <NO-CARRIER,BROADCAST,MULTICAST,UP> mtu 1500 qdisc noqueue state DOWN group default
>    link/ether 3a:0b:a0:e1:16:29 brd ff:ff:ff:ff:ff:ff
>    inet 172.17.0.1/16 brd 172.17.255.255 scope global docker0
>       valid_lft forever preferred_lft forever
>    inet6 fe80::380b:a0ff:fee1:1629/64 scope link
>       valid_lft forever preferred_lft forever
>
>$ GZ_VERBOSE=1 GZ_PARTITION=relay GZ_IP=192.168.64.2 gz sim -s -v4 ./worlds/zephyr_runway.sdf
>...
>```
>
>#### In Macos
>```
>$ ifconfig
>...JUNK...
>en0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500
>        options=6460<TSO4,TSO6,CHANNEL_IO,PARTIAL_CSUM,ZEROINVERT_CSUM>
>        ether 16:de:85:51:20:ae
>        inet6 fe80::18c2:9734:bca9:38ed%en0 prefixlen 64 secured scopeid 0xe
>        inet 10.186.81.30 netmask 0xfffff000 broadcast 10.186.95.255
>        nd6 options=201<PERFORMNUD,DAD>
>        media: autoselect
>        status: active
>...JUNK...
>bridge100: flags=8a63<UP,BROADCAST,SMART,RUNNING,ALLMULTI,SIMPLEX,MULTICAST> mtu 1500
>        options=63<RXCSUM,TXCSUM,TSO4,TSO6>
>        ether be:d0:74:58:a9:64
>        inet 192.168.64.1 netmask 0xffffff00 broadcast 192.168.64.255
>        inet6 fe80::bcd0:74ff:fe58:a964%bridge100 prefixlen 64 scopeid 0x1a
>        inet6 fdc0:b9af:df66:761f:1c4c:2a9e:daf4:2723 prefixlen 64 autoconf secured
>        Configuration:
>                id 0:0:0:0:0:0 priority 0 hellotime 0 fwddelay 0
>                maxage 0 holdcnt 0 proto stp maxaddr 100 timeout 1200
>                root id 0:0:0:0:0:0 priority 0 ifcost 0 port 0
>                ipfilter disabled flags 0x0
>        member: vmenet0 flags=10803<LEARNING,DISCOVER,PRIVATE,CSUM>
>                ifmaxaddr 0 port 25 priority 0 path cost 0
>        nd6 options=201<PERFORMNUD,DAD>
>        media: autoselect
>        status: active
>
>
>$ GZ_RELAY=192.168.64.2 GZ_PARTITION=relay GZ_IP=10.186.81.30 GZ_VERBOSE=1 gz sim -g -v4
>...
>```
> </details>

In the future this should all be automated by some script/docker compose, but here we are for now.

Steps:
1. Get colima VM's IP. Run `colima status` and note the IP. I will refer to this as `[COLIMA IP]`.
1. Find our Mac's IP. This can be seen by option(⌥) + click on the wifi icon and reading the "IP Address" field, or by running `ifconfig` and finding your current adapter (`en0` if you're on WiFi. Shortcut is `ipconfig getifaddr en0`). This IP will be called `[MAC IP]`.
1. Start the Gazebo docker container via `docker run -it --net=host --rm --entrypoint "bash" ardupilot-gazebo`. This should get you a terminal.
1. In the docker container, run `GZ_PARTITION=relay GZ_IP=[COLIMA IP] gz sim -s ./worlds/zephyr_runway.sdf`.
1. Back in MacOS, now run `GZ_RELAY=[COLIMA IP] GZ_PARTITION=relay GZ_IP=[MAC IP] gz sim -g`

And you should be done! 

A few notes:
- The `GZ_PARTITION` variable doesn't have to equal "relay" exactly, it just needs to be matching strings.
- To debug, set the `GZ_VERBOSE=1` environment variable, and pass `-v4` as an arg to `gz sim`.
- Technically you don't need to launch the container into a shell but again this should all be automated later by real scripts.
- To debug inside the docker container I recommend `apt-get install iproute2 net-tools` for the `ip` command and `ifconfig` command respectively.
- This setup doesn't work fully yet. Geometry has not yet been figured out.